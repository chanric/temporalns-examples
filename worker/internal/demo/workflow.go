package demo

import (
	"time"

	"go.temporal.io/sdk/temporal"
	"go.temporal.io/sdk/workflow"
)

const (
	WorkflowType     = "TimingWorkflow"
	DefaultTaskQueue = "temporalns-example"
)

// releaseMessage identifies the release in Workflow results. Dockerfile.cloud-run sets it at build time.
var releaseMessage = "Hello from the first release"

var scheduledStartTimeKey = temporal.NewSearchAttributeKeyTime("TemporalScheduledStartTime")

type Timing struct {
	BuildID            string
	Message            string
	SubmittedAt        time.Time
	ExecutionStartedAt time.Time
	WorkerStartedAt    time.Time
	FinishedAt         time.Time
}

// TimingWorkflow reports which build ran and how long the Workflow took.
func TimingWorkflow(ctx workflow.Context, submittedAt time.Time) (Timing, error) {
	workflowInfo := workflow.GetInfo(ctx)
	// A direct client supplies its submission time. Schedules pass null, which
	// decodes to the zero time, so look up the scheduled time in the search attributes.
	if submittedAt.IsZero() {
		submittedAt = workflowInfo.WorkflowStartTime
		if scheduledAt, found := workflow.GetTypedSearchAttributes(ctx).GetTime(scheduledStartTimeKey); found {
			submittedAt = scheduledAt
		}
	}

	timing := Timing{
		BuildID:            workflowInfo.GetCurrentBuildID(),
		Message:            releaseMessage,
		SubmittedAt:        submittedAt,
		ExecutionStartedAt: workflowInfo.WorkflowStartTime,
		WorkerStartedAt:    workflow.Now(ctx),
	}
	logger := workflow.GetLogger(ctx)
	logger.Info("Workflow started",
		"submitted_at", timing.SubmittedAt,
		"execution_started_at", timing.ExecutionStartedAt,
		"worker_started_at", timing.WorkerStartedAt)
	logger.Info("Worker release", "build_id", timing.BuildID, "message", timing.Message)

	// A durable timer creates another Workflow Task when it fires.
	// The AgentCore demo checks the build on each completed task.
	if err := workflow.Sleep(ctx, 5*time.Second); err != nil {
		return Timing{}, err
	}

	timing.FinishedAt = workflow.Now(ctx)
	logger.Info("Workflow finished", "finished_at", timing.FinishedAt,
		"elapsed", timing.FinishedAt.Sub(timing.WorkerStartedAt))
	return timing, nil
}
