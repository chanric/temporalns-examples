package demo

import (
	"os"

	"go.temporal.io/sdk/client"
	"go.temporal.io/sdk/contrib/envconfig"
)

func Dial() (client.Client, error) {
	options, err := envconfig.LoadDefaultClientOptions()
	if err != nil {
		return nil, err
	}
	return client.Dial(options)
}

func TaskQueue() string {
	if value := os.Getenv("TEMPORAL_TASK_QUEUE"); value != "" {
		return value
	}
	return DefaultTaskQueue
}
