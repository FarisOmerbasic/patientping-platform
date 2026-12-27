terraform {
  backend "s3" {
    bucket       = "pp-tfstate-586631277130"
    key          = "platform/eks.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}
