# 3.x called the account module module.grafana_cloud, once per grafana_cloud.enabled. Without this, upgrading would destroy
# and recreate the grafana-cloud role and the PDC agent. Its resources carry on in the account module, whose own moved
# blocks add the new counts.
moved {
  from = module.grafana_cloud[0]
  to   = module.account
}
