package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/chanric/temporalns-examples/worker/internal/awsworker"
	"github.com/chanric/temporalns-examples/worker/internal/demo"
	"go.temporal.io/sdk/client"
	"go.temporal.io/sdk/worker"
	"go.temporal.io/sdk/workflow"
)

const workerStartTimeout = 20 * time.Second

// startWorker opens connections after AgentCore restores the Runtime snapshot.
func startWorker(ctx context.Context, version worker.WorkerDeploymentVersion) (func(), error) {
	ctx, cancel := context.WithTimeout(ctx, workerStartTimeout)
	defer cancel()
	options := client.Options{
		HostPort:  os.Getenv("TEMPORAL_ADDRESS"),
		Namespace: os.Getenv("TEMPORAL_NAMESPACE"),
	}
	// Read the Cloud key when polling starts so a key rotation needs no new ZIP.
	if arn := os.Getenv("TEMPORAL_API_KEY_SECRET_ARN"); arn != "" {
		if err := awsworker.LoadAPIKey(&options, arn); err != nil {
			return nil, err
		}
	}
	c, err := client.DialContext(ctx, options)
	if err != nil {
		return nil, err
	}

	w := worker.New(c, demo.TaskQueue(), worker.Options{
		DeploymentOptions: worker.DeploymentOptions{UseVersioning: true, Version: version},
		WorkerStopTimeout: 8 * time.Second,
	})
	w.RegisterWorkflowWithOptions(demo.TimingWorkflow, workflow.RegisterOptions{
		Name: demo.WorkflowType, VersioningBehavior: workflow.VersioningBehaviorPinned,
	})
	if err := w.Start(); err != nil {
		c.Close()
		return nil, fmt.Errorf("start polling: %w", err)
	}
	return func() { w.Stop(); c.Close() }, nil
}

func main() {
	version := worker.WorkerDeploymentVersion{
		DeploymentName: os.Getenv("TEMPORAL_DEPLOYMENT_NAME"),
		BuildID:        os.Getenv("TEMPORAL_BUILD_ID"),
	}
	if version.DeploymentName == "" || version.BuildID == "" {
		log.Fatal("Set TEMPORAL_DEPLOYMENT_NAME and TEMPORAL_BUILD_ID")
	}
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer cancel()
	session := &session{version: version, start: func() (func(), error) { return startWorker(ctx, version) }}
	server := &http.Server{Addr: ":8080", Handler: session.handler(), ReadHeaderTimeout: 5 * time.Second}
	go func() {
		<-ctx.Done()
		server.Close()
	}()
	if err := server.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
	session.drain()
}

// A Runtime session can receive several invocations for the same Worker.
type session struct {
	version worker.WorkerDeploymentVersion
	start   func() (func(), error)

	// busy lets health checks respond while mu is held to start or stop the Worker.
	busy  atomic.Bool
	mu    sync.Mutex
	stop  func()
	timer *time.Timer
}

// invocation is the payload Temporal sends to start a Worker.
type invocation struct {
	DeploymentName string `json:"deploymentName"`
	BuildID        string `json:"buildId"`
}

func (s *session) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /ping", func(w http.ResponseWriter, r *http.Request) {
		status := "Healthy"
		if s.busy.Load() {
			status = "HealthyBusy"
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{"status": status})
	})
	mux.HandleFunc("POST /invocations", func(w http.ResponseWriter, r *http.Request) {
		var requested invocation
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(&requested); err != nil {
			http.Error(w, "Send a JSON object with deploymentName and buildId", http.StatusBadRequest)
			return
		}
		if requested.DeploymentName != s.version.DeploymentName || requested.BuildID != s.version.BuildID {
			log.Printf("rejected invocation for %q build %q", requested.DeploymentName, requested.BuildID)
			http.Error(w, fmt.Sprintf("This endpoint runs Deployment %q build %q", s.version.DeploymentName, s.version.BuildID), http.StatusConflict)
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		// Reuse the poller when AgentCore sends another invocation to this session.
		if s.stop == nil {
			s.busy.Store(true)
			stop, err := s.start()
			if err != nil {
				s.busy.Store(false)
				log.Printf("start Worker: %v", err)
				http.Error(w, "Worker failed to start", http.StatusServiceUnavailable)
				return
			}
			s.stop = stop
		}
		// Keep polling long enough to handle the task that follows the five-second timer.
		if s.timer != nil {
			s.timer.Stop()
		}
		var timer *time.Timer
		timer = time.AfterFunc(30*time.Second, func() {
			s.mu.Lock()
			defer s.mu.Unlock()
			// A newer invocation may have extended the polling window while this callback waited.
			if s.timer == timer {
				s.stop()
				s.stop = nil
				s.busy.Store(false)
			}
		})
		s.timer = timer
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"polling":true}`))
	})
	return mux
}

func (s *session) drain() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.timer != nil {
		s.timer.Stop()
		s.timer = nil
	}
	if s.stop != nil {
		s.stop()
		s.stop = nil
		s.busy.Store(false)
	}
}
