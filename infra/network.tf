module "vpc" {
  source                  = "terraform-aws-modules/vpc/aws"
  version                 = "6.9.0"
  cidr                    = "10.30.0.0/16"
  public_subnets          = ["10.30.1.0/24", "10.30.2.0/24"]
  azs                     = ["us-east-1a", "us-east-1b"]
  name                    = "pp-eks"
  map_public_ip_on_launch = true
}
