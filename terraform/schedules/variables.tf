variable "temporal_address" {
  description = "Temporal gRPC endpoint."
  type        = string
  default     = "localhost:7233"
}

variable "temporal_namespace" {
  description = "Temporal Namespace where the Schedules are created."
  type        = string
  default     = "default"
}

variable "task_queue" {
  description = "Task Queue polled by a Worker that registers TimingWorkflow."
  type        = string
  default     = "temporalns-example"
}

variable "pilot_start_at" {
  description = "Start of the pilot window as an RFC 3339 timestamp."
  type        = string
}

variable "pilot_end_at" {
  description = "End of the pilot window as an RFC 3339 timestamp."
  type        = string
}
