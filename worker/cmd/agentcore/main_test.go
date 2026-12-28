package main

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"go.temporal.io/sdk/worker"
)

var testVersion = worker.WorkerDeploymentVersion{DeploymentName: "assistant", BuildID: "build-1"}

const testInvocation = `{"deploymentName":"assistant","buildId":"build-1"}`

func TestSession(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		starts, stops := 0, 0
		s := &session{version: testVersion, start: func() (func(), error) {
			starts++
			return func() { stops++ }, nil
		}}
		defer s.drain()
		handler := s.handler()
		check := func(method, path, body string) {
			t.Helper()
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, httptest.NewRequest(method, path, strings.NewReader(testInvocation)))
			if response.Code != http.StatusOK || response.Body.String() != body {
				t.Fatalf("%s returned %d %s", path, response.Code, response.Body)
			}
		}
		check("GET", "/ping", "{\"status\":\"Healthy\"}\n")
		check("POST", "/invocations", `{"polling":true}`)
		time.Sleep(20 * time.Second)
		check("POST", "/invocations", `{"polling":true}`)
		time.Sleep(20 * time.Second)
		check("GET", "/ping", "{\"status\":\"HealthyBusy\"}\n")
		time.Sleep(11 * time.Second)
		synctest.Wait()
		check("GET", "/ping", "{\"status\":\"Healthy\"}\n")
		if starts != 1 || stops != 1 {
			t.Fatalf("starts=%d stops=%d", starts, stops)
		}
	})
}

func TestWorkerStartFailure(t *testing.T) {
	s := &session{version: testVersion, start: func() (func(), error) { return nil, errors.New("unavailable") }}
	response := httptest.NewRecorder()
	s.handler().ServeHTTP(response, httptest.NewRequest("POST", "/invocations", strings.NewReader(testInvocation)))
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("got status %d", response.Code)
	}
}

func TestInvocationRejectsAnotherVersion(t *testing.T) {
	s := &session{version: testVersion, start: func() (func(), error) {
		t.Fatal("started a Worker for a rejected invocation")
		return nil, nil
	}}
	for body, want := range map[string]int{
		`{"deploymentName":"assistant","buildId":"build-2"}`: http.StatusConflict,
		`{"deploymentName":"other","buildId":"build-1"}`:     http.StatusConflict,
		``: http.StatusBadRequest,
	} {
		response := httptest.NewRecorder()
		s.handler().ServeHTTP(response, httptest.NewRequest("POST", "/invocations", strings.NewReader(body)))
		if response.Code != want {
			t.Errorf("%q returned %d, want %d", body, response.Code, want)
		}
	}
}

func TestPingWhileWorkerStarts(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		started := make(chan struct{})
		s := &session{version: testVersion, start: func() (func(), error) {
			<-started
			return func() {}, nil
		}}
		handler := s.handler()
		go handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("POST", "/invocations", strings.NewReader(testInvocation)))
		synctest.Wait()
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, httptest.NewRequest("GET", "/ping", nil))
		if response.Body.String() != "{\"status\":\"HealthyBusy\"}\n" {
			t.Errorf("unexpected status %s", response.Body)
		}
		close(started)
		synctest.Wait()
		s.drain()
	})
}
