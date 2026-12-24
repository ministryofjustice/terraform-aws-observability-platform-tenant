module "account" {
  source = "./modules/account"

  stack                             = var.stack
  data_sources                      = var.data_sources
  observability_platform_account_id = var.observability_platform_account_id
  additional_policies               = var.additional_policies
  pdc_agent                         = var.pdc_agent
  tags                              = var.tags
}
