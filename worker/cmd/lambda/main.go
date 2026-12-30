package main

import (
	"log"
	"os"

	"github.com/chanric/temporalns-examples/worker/internal/awsworker"
	"github.com/chanric/temporalns-examples/worker/internal/demo"

	"go.temporal.io/sdk/contrib/aws/lambdaworker"
	"go.temporal.io/sdk/worker"
	"go.temporal.io/sdk/workflow"
)

func main() {
	deployment := worker.WorkerDeploymentVersion{
		DeploymentName: os.Getenv("TEMPORAL_DEPLOYMENT_NAME"),
		BuildID:        os.Getenv("TEMPORAL_BUILD_ID"),
	}
	if deployment.DeploymentName == "" || deployment.BuildID == "" {
		log.Fatal("Set TEMPORAL_DEPLOYMENT_NAME and TEMPORAL_BUILD_ID")
	}

	// An invocation starts a Worker that polls Temporal for Workflow Tasks.
	lambdaworker.RunWorker(deployment, func(options *lambdaworker.Options) error {
		if secretARN := os.Getenv("TEMPORAL_API_KEY_SECRET_ARN"); secretARN != "" {
			if err := awsworker.LoadAPIKey(&options.ClientOptions, secretARN); err != nil {
				return err
			}
		}
		options.TaskQueue = demo.TaskQueue()
		options.RegisterWorkflowWithOptions(demo.TimingWorkflow, workflow.RegisterOptions{
			Name:               demo.WorkflowType,
			VersioningBehavior: workflow.VersioningBehaviorPinned,
		})
		return nil
	})
}
