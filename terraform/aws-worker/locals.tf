locals {
  package_path   = "${path.module}/../../dist/worker.zip"
  package_exists = fileexists(local.package_path)

  # Published by Temporal for its Cloud Worker Controllers.
  temporal_cloud_invocation_roles = [
    "arn:aws:iam::902542641901:role/wci-lambda-invoke",
    "arn:aws:iam::160190466495:role/wci-lambda-invoke",
    "arn:aws:iam::819232936619:role/wci-lambda-invoke",
    "arn:aws:iam::829909441867:role/wci-lambda-invoke",
    "arn:aws:iam::354116250941:role/wci-lambda-invoke",
  ]
  invocation_principals  = var.temporal_mode == "cloud" ? local.temporal_cloud_invocation_roles : var.temporal_server_role_arn[*]
  invocation_role_arn    = var.existing_invocation_role == null ? module.temporal_invocation[0].role_arn : var.existing_invocation_role.arn
  invocation_external_id = var.existing_invocation_role == null ? random_uuid.invocation_external_id[0].result : var.existing_invocation_role.external_id
}
