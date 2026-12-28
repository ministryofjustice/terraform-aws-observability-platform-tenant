# The role's name and trust are fixed by Observability Platform: its secret policy and KMS key only trust the role
# "<cluster>-grafana-alloy" by name, through aws:PrincipalArn.
resource "aws_iam_role" "alloy" {
  count = local.enabled ? 1 : 0

  name = local.role_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/eks-cluster-name"           = var.cluster_name
          "aws:RequestTag/kubernetes-namespace"       = local.namespace
          "aws:RequestTag/kubernetes-service-account" = sort(keys(local.collectors))
        }
      }
    }]
  })

  tags = var.tags
}

# Only the cluster's own secret and the key that encrypts it, in Observability Platform's account.
resource "aws_iam_role_policy" "alloy" {
  count = local.enabled ? 1 : 0

  name = "read-grafana-ingest"
  role = aws_iam_role.alloy[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
        Resource = "${local.secret}-??????"
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = "arn:aws:kms:${local.observability_platform_region}:${var.observability_platform_account_id}:key/*"
        Condition = {
          StringEquals = { "kms:ViaService" = "secretsmanager.${local.observability_platform_region}.amazonaws.com" }
          ArnLike      = { "kms:EncryptionContext:SecretARN" = "${local.secret}-??????" }
        }
      }
    ]
  })
}

resource "aws_eks_pod_identity_association" "alloy" {
  for_each = local.collectors

  cluster_name    = var.cluster_name
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  service_account = each.key
  role_arn        = aws_iam_role.alloy[0].arn

  tags = var.tags
}

# As for Fluent Bit, allow the associations to propagate before EKS admits the pods.
resource "time_sleep" "pod_identity" {
  count = local.enabled ? 1 : 0

  create_duration = "30s"
  triggers = {
    association_ids = join(",", [for association in aws_eks_pod_identity_association.alloy : association.id])
  }
}
