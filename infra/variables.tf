# Region for all resources. New Zealand North is the closest region
# allowed by the Azure for Students region policy.
variable "location" {
  default = "newzealandnorth"
}

# Tags on every resource, for ownership and cost reporting
variable "tags" {
  default = {
    Environment = "demo"
    Owner       = "aouss"
    CostCentre  = "portfolio"
  }
}
