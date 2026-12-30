package main

import (
	"log"
	"os"
	"time"

	"github.com/chanric/temporalns-examples/worker/internal/demo"
	"go.temporal.io/sdk/worker"
	"go.temporal.io/sdk/workflow"
)

func main() {
	deploymentVersion := worker.WorkerDeploymentVersion{
		DeploymentName: os.Getenv("TEMPORAL_DEPLOYMENT_NAME"),
		BuildID:        os.Getenv("TEMPORAL_BUILD_ID"),
	}
	if deploymentVersion.DeploymentName == "" || deploymentVersion.BuildID == "" {
		log.Fatal("Set TEMPORAL_DEPLOYMENT_NAME and TEMPORAL_BUILD_ID")
	}

	temporalClient, err := demo.Dial()
	if err != nil {
		log.Fatalf("connect to Temporal: %v", err)
	}
	defer temporalClient.Close()

	cloudRunWorker := worker.New(temporalClient, demo.TaskQueue(), worker.Options{
		DeploymentOptions: worker.DeploymentOptions{
			UseVersioning: true,
			Version:       deploymentVersion,
		},
		WorkerStopTimeout: 8 * time.Second,
	})
	// Pin each run to its first build so this pool can drain after new runs switch builds.
	cloudRunWorker.RegisterWorkflowWithOptions(demo.TimingWorkflow, workflow.RegisterOptions{
		Name:               demo.WorkflowType,
		VersioningBehavior: workflow.VersioningBehaviorPinned,
	})
	if err := cloudRunWorker.Run(worker.InterruptCh()); err != nil {
		log.Fatalf("run Cloud Run Worker: %v", err)
	}
}
