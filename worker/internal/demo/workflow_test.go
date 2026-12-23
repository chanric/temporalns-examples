package demo

import (
	"testing"
	"time"

	"go.temporal.io/sdk/temporal"
	"go.temporal.io/sdk/testsuite"
)

func TestTimingWorkflowSubmittedAt(t *testing.T) {
	executionStartedAt := time.Date(2026, 12, 22, 6, 1, 15, 0, time.UTC)
	scheduledAt := executionStartedAt.Add(-time.Second)
	clientSubmittedAt := executionStartedAt.Add(-2 * time.Second)

	tests := []struct {
		name         string
		input        any
		withSchedule bool
		expectedTime time.Time
	}{
		{
			name:         "Schedule supplies null input",
			withSchedule: true,
			expectedTime: scheduledAt,
		},
		{
			name:         "Direct start supplies a timestamp",
			input:        clientSubmittedAt,
			expectedTime: clientSubmittedAt,
		},
		{
			name:         "Start supplies neither timestamp",
			expectedTime: executionStartedAt,
		},
	}

	for _, testCase := range tests {
		t.Run(testCase.name, func(t *testing.T) {
			var suite testsuite.WorkflowTestSuite
			env := suite.NewTestWorkflowEnvironment()
			env.SetStartTime(executionStartedAt)
			env.RegisterWorkflow(TimingWorkflow)
			if testCase.withSchedule {
				attributes := temporal.NewSearchAttributes(
					temporal.NewSearchAttributeKeyTime("TemporalScheduledStartTime").ValueSet(scheduledAt),
				)
				if err := env.SetTypedSearchAttributesOnStart(attributes); err != nil {
					t.Fatal(err)
				}
			}
			env.ExecuteWorkflow(WorkflowType, testCase.input)
			if err := env.GetWorkflowError(); err != nil {
				t.Fatal(err)
			}
			var result Timing
			if err := env.GetWorkflowResult(&result); err != nil {
				t.Fatal(err)
			}
			if !result.SubmittedAt.Equal(testCase.expectedTime) {
				t.Errorf("SubmittedAt = %s, want %s", result.SubmittedAt, testCase.expectedTime)
			}
		})
	}
}
