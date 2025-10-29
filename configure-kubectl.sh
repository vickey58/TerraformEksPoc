#!/bin/bash
# Auto-generated kubectl configuration script
    
echo "Configuring kubectl for cluster: spark-cluster"
aws eks update-kubeconfig --region us-east-1 --name spark-cluster
    
echo "Waiting for nodes to be ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=300s
    
echo "Cluster is ready! Nodes:"
kubectl get nodes
    
echo ""
echo "You can now deploy Kubernetes resources:"
echo "  cd kubernetes && terraform init && terraform apply"
