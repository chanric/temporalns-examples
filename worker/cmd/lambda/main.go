package main

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	"github.com/chanric/temporalns-examples/worker/internal/demo"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/secretsmanager"
	"go.temporal.io/sdk/client"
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

	lambdaworker.RunWorker(deployment, func(options *lambdaworker.Options) error {
		if secretARN := os.Getenv("TEMPORAL_API_KEY_SECRET_ARN"); secretARN != "" {
			if err := loadAPIKey(&options.ClientOptions, secretARN); err != nil {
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

func loadAPIKey(options *client.Options, secretARN string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	awsConfig, err := config.LoadDefaultConfig(ctx)
	if err != nil {
		return fmt.Errorf("load AWS configuration: %w", err)
	}
	secret, err := secretsmanager.NewFromConfig(awsConfig).GetSecretValue(ctx,
		&secretsmanager.GetSecretValueInput{SecretId: aws.String(secretARN)})
	if err != nil {
		return fmt.Errorf("read Temporal API key from Secrets Manager: %w", err)
	}
	var credentials struct {
		APIKey string `json:"apiKey"`
	}
	if err := json.Unmarshal([]byte(aws.ToString(secret.SecretString)), &credentials); err != nil {
		return fmt.Errorf("Temporal API key secret must be a JSON object with a string apiKey field")
	}
	key := strings.TrimSpace(credentials.APIKey)
	if key == "" {
		return fmt.Errorf("Temporal API key secret must contain a non-empty apiKey field")
	}
	options.Credentials = client.NewAPIKeyStaticCredentials(key)
	if options.ConnectionOptions.TLS == nil {
		options.ConnectionOptions.TLS = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return nil
}
