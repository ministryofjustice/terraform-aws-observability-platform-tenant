# 4.0.0 turns each data source policy on or off with var.data_sources, so its attachment gained a count. Without these,
# upgrading from 3.x would destroy and recreate the attachments.
moved {
  from = aws_iam_role_policy_attachment.cloudwatch_readonly_access
  to   = aws_iam_role_policy_attachment.cloudwatch_readonly_access[0]
}

moved {
  from = aws_iam_role_policy_attachment.amazon_prometheus_query_access
  to   = aws_iam_role_policy_attachment.amazon_prometheus_query_access[0]
}

moved {
  from = aws_iam_role_policy_attachment.xray_readonly_access
  to   = aws_iam_role_policy_attachment.xray_readonly_access[0]
}
