resource "aws_iam_role" "ebs_csi" {
  name               = "pp-ebs-csi"
  assume_role_policy = file("${path.module}/ebs-csi-trust.json")
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}
