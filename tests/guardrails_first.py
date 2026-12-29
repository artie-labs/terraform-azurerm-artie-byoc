#!/usr/bin/env python3
"""Read `terraform graph` and fail if the cluster or Artie's sign-in does not wait for the guardrails."""
import re, sys
edges = {}
for a, b in re.findall(r'"([^"]+)"\s*->\s*"([^"]+)"', sys.stdin.read()):
    clean = lambda s: re.sub(r"^\[root\] | \(expand\)$", "", s)
    edges.setdefault(clean(a), set()).add(clean(b))
def reach(n, seen):
    for m in edges.get(n, ()):
        if m not in seen:
            seen.add(m); reach(m, seen)
    return seen
bad = [r for r in ("azurerm_kubernetes_cluster.cluster", "azurerm_federated_identity_credential.artie_aws", "azurerm_role_assignment.deploy")
       if "azurerm_subscription_policy_assignment.guardrail" not in reach(r, set())]
print("does not wait for the guardrails: " + ", ".join(bad) if bad else "guardrails come first")
sys.exit(bool(bad))
