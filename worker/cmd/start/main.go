package main

import (
	"context"
	"fmt"
	"log"
	"time"

	"github.com/chanric/temporalns-examples/worker/internal/demo"

	enumspb "go.temporal.io/api/enums/v1"
	"go.temporal.io/sdk/client"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	temporalClient, err := demo.Dial()
	if err != nil {
		return err
	}
	defer temporalClient.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	submittedAt := time.Now().UTC()
	execution, err := temporalClient.ExecuteWorkflow(ctx, client.StartWorkflowOptions{
		TaskQueue: demo.TaskQueue(),
	}, demo.WorkflowType, submittedAt)
	if err != nil {
		return fmt.Errorf("start Workflow: %w", err)
	}
	fmt.Printf("Workflow %s (run %s)\n", execution.GetID(), execution.GetRunID())

	var timing demo.Timing
	if err := execution.Get(ctx, &timing); err != nil {
		return fmt.Errorf("wait for Workflow: %w", err)
	}

	queuedAt, pickedUpAt, err := firstTaskTimes(ctx, temporalClient, execution)
	if err != nil {
		return fmt.Errorf("read Workflow Event History: %w", err)
	}

	fmt.Println("Client submitted  ", timestamp(submittedAt))
	fmt.Println("Execution started ", timestamp(timing.ExecutionStartedAt))
	fmt.Println("First task queued ", timestamp(queuedAt))
	fmt.Println("First task started", timestamp(pickedUpAt))
	fmt.Println("First task wait   ", pickedUpAt.Sub(queuedAt))
	fmt.Println("Workflow began    ", timestamp(timing.WorkerStartedAt))
	fmt.Println("Workflow finished ", timestamp(timing.FinishedAt))
	fmt.Println("Workflow elapsed  ", timing.FinishedAt.Sub(timing.WorkerStartedAt))
	return nil
}

// firstTaskTimes uses server timestamps to measure how long the first task waited for a Worker.
func firstTaskTimes(ctx context.Context, c client.Client, execution client.WorkflowRun) (time.Time, time.Time, error) {
	history := c.GetWorkflowHistory(ctx, execution.GetID(), execution.GetRunID(), false, enumspb.HISTORY_EVENT_FILTER_TYPE_ALL_EVENT)
	var queuedAt time.Time
	for history.HasNext() {
		event, err := history.Next()
		if err != nil {
			return time.Time{}, time.Time{}, err
		}
		switch event.GetEventType() {
		case enumspb.EVENT_TYPE_WORKFLOW_TASK_SCHEDULED:
			if queuedAt.IsZero() {
				queuedAt = event.GetEventTime().AsTime()
			}
		case enumspb.EVENT_TYPE_WORKFLOW_TASK_STARTED:
			if !queuedAt.IsZero() {
				return queuedAt, event.GetEventTime().AsTime(), nil
			}
		}
	}
	return time.Time{}, time.Time{}, fmt.Errorf("first Workflow Task timestamps were missing")
}

func timestamp(value time.Time) string {
	return value.UTC().Format(time.RFC3339Nano)
}
