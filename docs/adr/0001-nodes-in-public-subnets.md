# ADR 0001: Run the EKS nodes in public subnets, without a NAT gateway

- **Status:** accepted
- **Date:** 2026-12-27

## Context

The EKS cluster (`infra/`) has two EC2 nodes in two availability zones. Each node needs a way out to the internet, to pull images and to reach the cluster's API.

The cluster is for practice. It's made with `terraform apply`, used for about an hour and destroyed again. It holds no real patient data.

## Options considered

1. **Public subnets.** Each node has a public address and goes out through the internet gateway. The gateway is free, and a public address costs about $3.60 a month while it exists.
2. **Private subnets with a NAT gateway.** The nodes have only private addresses, and the NAT gateway takes their traffic out. It costs about $32 a month, plus a charge for the data that goes through it.

## Decision

Public subnets in `us-east-1a` and `us-east-1b`, and no NAT gateway. For a cluster that exists for an hour at a time, the NAT gateway would add cost and one more thing to destroy.

## Consequences

- No NAT gateway to pay for.
- Every node has a public address, so only its security group stands between it and the internet. Today no rule lets in traffic from the internet.
- One wrong rule is enough: a port opened to `0.0.0.0/0` can be reached by anyone. In a private subnet the same mistake would not make the node reachable, because it has no public address.
- A cluster that runs all the time, or that holds real data, should have its nodes in private subnets. In the VPC module that means private subnets and a NAT gateway, and the node group moved to them.
