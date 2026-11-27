---
name: oracle-cloud
description: Use for any Oracle Cloud Infrastructure (OCI) task, before answering or calling the oci MCP server or the oci CLI. Covers Always Free limits, the home-region rule, "out of host capacity", idle reclamation, cost safety, CLI and MCP auth, and the double firewall that blocks web servers.
---

# Oracle Cloud Infrastructure (OCI)

The user has a personal OCI account, mainly to host small servers (for
example a web server) on the Always Free tier. Facts below come from
Oracle's Always Free page, read on 2026-11-27:
<https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm>.
Limits change: re-read that page before quoting a number as current.

## Tools in this setup

- `oci` CLI (`oci.enable`, `modules/home/cli/oci-cli.nix`). State lives in
  `~/.oci/`, not in the Nix config.
- `oci` MCP server (`oracle.oci-cloud-mcp-server`, from
  <https://github.com/oracle/mcp>): wraps the OCI Python SDK. Tools:
  `find_oci_api`, `list_client_operations`, `describe_oci_operation`,
  `invoke_oci_api`. Call shape: `client_fqn='oci.core.ComputeClient'`,
  `operation='list_instances'`, `params={...}`.
- Both read `~/.oci/config`, profile `krappramiro` (option
  `oci.profile`), with a session token from `oci session authenticate`.
  The CLI gets `OCI_CLI_PROFILE` and `OCI_CLI_AUTH=security_token` as
  session variables, so plain `oci ...` works in a new shell. If the
  shell predates the switch, pass `--profile krappramiro --auth
  security_token`.
- The session token expires (about an hour, refreshable up to a day). On
  an auth error, ask the user to run `! oci session refresh`, or, once
  that fails, `! oci session authenticate --region sa-valparaiso-1
  --profile-name krappramiro`. For long-lived access the user can switch
  to an API key (`oci setup config`).
- Never read or print the private key or token files under `~/.oci/`.

## Cost safety (hard rule)

Before creating, resizing or upgrading anything, confirm with the user.
Only these shapes and sizes are free; anything else bills once the
30-day trial credit ends, or after an upgrade to Pay As You Go:

| Resource | Always Free limit |
|---|---|
| Ampere A1 (`VM.Standard.A1.Flex`) | 1,500 OCPU hours and 9,000 GB hours a month = 2 OCPU + 12 GB, as 1 VM or 2 VMs of 1 OCPU |
| AMD micro (`VM.Standard.E2.1.Micro`) | 2 VMs, each 1/8 OCPU, 1 GB RAM, 50 Mbps |
| Boot + block volumes | 200 GB combined, 5 backups. Default boot volume 50 GB. |
| Object storage | 20 GB |
| Outbound data | 10 TB a month |
| Flexible load balancer | 1, 10 Mbps |
| Network load balancer | 1 |
| VCNs | 2 |

Always Free compute and volumes exist only in the **home region**, set
at signup and never changeable. The user's home region is **Chile West
(Valparaíso)**: identifier `sa-valparaiso-1`, region key `VAP`, realm
`OC1`, **1 availability domain**. Use it as the default `--region` and
create every free resource there. (`oci iam region-subscription list`
shows `is-home-region` to confirm.)

Pay As You Go keeps Always Free resources free and bills only usage
above the limits. Suggest a budget alert whenever the user upgrades.

## Known problems

- **"Out of host capacity"** creating an A1 VM: a temporary lack of free
  shapes in the home region. Valparaíso has only one availability
  domain, so "try another AD" does not apply: retry later or try a
  smaller size. Upgrading to Pay As You Go usually helps.
- **Idle reclamation**: Oracle may reclaim an Always Free VM when, over
  7 days, 95th-percentile CPU, network and (A1 only) memory are all under
  20%. A quiet personal site can qualify. Keep backups.
- **Port 25** outbound is blocked. Sending mail needs a relay or a
  service limit request.
- **A web server unreachable from outside**: two firewalls must allow
  the port. (1) OCI: an ingress rule in the subnet's security list or
  the VNIC's network security group, for TCP 80/443 from `0.0.0.0/0`.
  (2) The OS: Oracle's Ubuntu images ship iptables rules that reject
  everything except SSH (`/etc/iptables/rules.v4`, insert the ACCEPT
  rules before the REJECT one, persist with `netfilter-persistent
  save`); Oracle Linux uses `firewalld`. Check both before debugging
  the web server.
- A1 is ARM (`aarch64`): pick ARM images and ARM binaries or containers.

## Docs

- Always Free resources: link above.
- CLI: <https://docs.oracle.com/en-us/iaas/Content/API/Concepts/cliconcepts.htm>
- MCP servers: <https://github.com/oracle/mcp>
