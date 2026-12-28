module "eks" {
  source                 = "terraform-aws-modules/eks/aws"
  version                = "21.31.0"
  name                   = "pp-eks"
  kubernetes_version     = "1.36"
  vpc_id                 = module.vpc.vpc_id
  subnet_ids             = module.vpc.public_subnets
  endpoint_public_access = true

  create_kms_key              = false
  encryption_config           = null
  enabled_log_types           = []
  create_cloudwatch_log_group = false

  addons = {
    vpc-cni                = { before_compute = true }
    kube-proxy             = {}
    coredns                = {}
    eks-pod-identity-agent = { before_compute = true }
    aws-ebs-csi-driver = {
      pod_identity_association = [{
        role_arn        = aws_iam_role.ebs_csi.arn
        service_account = "ebs-csi-controller-sa"
      }]

    }
  }

  eks_managed_node_groups = {
    main = {
      instance_types = ["c7i-flex.large"]
      min_size       = 2
      max_size       = 2
      desired_size   = 2
    }
  }

  access_entries = {
    admin = {
      principal_arn = "arn:aws:iam::586631277130:role/pp-admin"
      policy_associations = {
        admin = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }
}
