# Sources

## Always there, or read from a service's own API

| Source | Switch on | Path | Status |
|---|---|---|---|
| **Audit**: API calls and identity sign-ins, every compartment, 365 days | Always on | Pull | Tested with real records |
| **Cloud Guard** problems and sightings | Enable Cloud Guard, root target | Pull | Problems tested; sightings not |
| **Vulnerability Scanning** | Recipe and target | Pull | Host scans tested; container scans not |
| **Data Safe** audit events and alerts | Register the database, start its trail | Pull | Audit events tested with real records; alerts not |
| **Bastion** sessions | Nothing beyond the bastion | Pull | Tested with real records |
| **Host logs** | Abstract forwarder on the host | Forwarder | Recommended over the Oracle agent, which did not deliver on the test tenancy's smallest shape |
| **Custom logs** from the Oracle Cloud Agent | Agent configuration into a log group | Pull | Not tested with a real record |

## Service logs

OCI writes none of these until each one is enabled on its resource. The ids are what OCI's ListServices returned on
2026-12-25 in one tenancy (44 services); other regions can differ. **1** enable first, **2** enable where the service
is used, **3** for troubleshooting. "Parsed" means a real or captured record went through the released parser; the rest
arrive with their detail under `labels`.

| | Service | `service` | Resource: categories | Why | Path | Bulk option | Parsed |
|---|---|---|---|---|---|---|---|
| 1 | Key Management Service | `keymanagementservice` | vault: `cryptooperations` | Every use of a Vault key | Pull | `bulk_vault_logs` | yes |
| 1 | Network Firewall | `ocinetworkfirewall` | networkfirewall: `threatlog`, `url_log`, `trafficlog`, `tunnellog` | Threat matches, URLs, tunnels, all traffic | Pull threat and URL logs; stream the traffic log | `bulk_network_firewall_logs` | yes |
| 1 | Object Storage | `objectstorage` | bucket: `read`, `write` | Who wrote, read or deleted an object. Audit does not record object reads and writes | Pull; reads on busy buckets can need a stream | `bulk_bucket_write_logs`, `bulk_bucket_read_logs` | yes |
| 1 | Virtual Cloud Network - Flowlogs | `flowlogs` | vcn: `vcn`; subnet: `all`, `subnet`; vnic: `vnic` | Every accepted and rejected connection | Pull on small networks, stream on busy ones | `bulk_vcn_flow_logs` | yes |
| 1 | WAF Service | `waf` | webappfirewall: `all` | Requests the WAF blocked or allowed | Pull | `bulk_waf_logs` | yes |
| 2 | API Gateway | `apigateway` | apideployment: `access`, `execution` | API calls and their outcome | Pull | `bulk_api_gateway_logs` | yes |
| 2 | Access Governance | `access_governance` | agcsgovernanceinstance: `diagnostic` | Access Governance diagnostics | Pull | one by one | not tested |
| 2 | Analytics Cloud | `oacnativeproduction` | analyticsinstance: `audit`, `diagnostic` | Analytics Cloud user audit | Pull | one by one | not tested |
| 2 | Autonomous Database Dedicated | `adbd` | cloudautonomousvmcluster: `nwlogsopc`, `mongologsopc`, `ordslogsopc`; autonomousvmcluster: `nwlogscc`, `mongologscc`, `ordslogscc`; autonomousdatabase: `migrationlogs`; autonomouscontainerdatabase: `unifiedauditlogs`, `databaselogs` | Unified audit of Autonomous Database on dedicated infrastructure | Pull | one by one | not tested |
| 2 | Cloud Guard - Query Results | `cloud_guard_query_results_prod` | cloudguarddatasource: `wlp_scheduled_query_logs` | Cloud Guard Instance Security scheduled query results; a paid tier | Pull | one by one | not tested |
| 2 | Cloud Guard - Raw Logs | `cloud_guard_raw_logs_prod` | cloudguardtarget: `wlp_raw_logs` | Cloud Guard Instance Security raw logs; a paid tier | Pull | one by one | not tested |
| 2 | Container Engine for Kubernetes | `oke-k8s-cp-prod` | clusterscluster: `kube-apiserver`, `all-service-logs`, `cloud-controller-manager`, `kube-controller-manager`, `kube-scheduler` | Kubernetes API server and control plane | Pull; stream if busy | `bulk_oke_api_logs` | not tested |
| 2 | DNS | `dns` | dnsresolver: `private_resolver_query_response` | Names looked up from the VCN | Pull; stream if busy | `bulk_dns_resolver_logs` | yes |
| 2 | Database Tools | `dbtools` | databasetoolsmcpserver: `invoke`, `mcpsystemlogs` | Database Tools connections and MCP server calls | Pull | one by one | not tested |
| 2 | Delegate Access Control Service | `delegateaccessprod` | delegationmanagementdelegationcontrol: `delegated_access` | Delegated administrator access | Pull | one by one | not tested |
| 2 | File Storage | `filestorage` | mounttarget: `nfslogs` | NFS file operations | Pull; stream if busy | one by one | not tested |
| 2 | Functions | `functions` | functionsapplication: `invoke` | Function output and errors | Pull | `bulk_functions_logs` | yes |
| 2 | Integration | `integration` | integrationinstance: `activitystream` | Oracle Integration activity stream; often carries Fusion data flows | Pull | one by one | not tested |
| 2 | Load Balancers | `loadbalancer` | loadbalancer: `access`, `error` | Client address, path and response of each request | Pull; stream if busy | `bulk_load_balancer_logs` | yes |
| 2 | Operator Access Control Service | `operatoraccessprod` | opctloperatorcontrol: `access`, `hypervisor_logs` | What Oracle operators did on your Exadata infrastructure | Pull | one by one | not tested |
| 2 | Site-To-Site VPN | `oci_c3_vpn` | ipsecconnection: `read` | VPN tunnel events | Pull | `bulk_vpn_logs` | not tested |
| 3 | Connector Hub | `och` | serviceconnector: `runlog` | Connector Hub runs: useful when troubleshooting a stream | Pull | one by one | yes |
| 3 | DevOps | `devops` | devopsproject: `all` | Build and deploy pipelines | Pull | one by one | not tested |
| 3 | Email Delivery | `emaildelivery` | emaildomain: `outboundaccepted`, `outboundrelayed` | Mail sent through OCI | Pull | one by one | not tested |
| 3 | Events Service | `cloudevents` | eventrule: `ruleexecutionlog` | Which Events rules ran | Pull | one by one | not tested |

### Not recommended for security

Service diagnostics with little security value. Enable one through `service_logs` if you need it.

| Service | `service` | Resource: categories |
|---|---|---|
| AI Data Platform | `aidataplatform` | aidataplatform: `audit` |
| Agent Tool Gateway | `genai-agent-tool-gateway` | generativeaiagentgateway: `access` |
| Agent Tool Gateway IAM | `genai-agent-tool-gateway-iam` | generativeaiagentgatewayiam: `access` |
| Application Dependency Management | `adm` | admremediationrecipe: `remediationrecipelogs` |
| Application Performance Monitoring | `apm` | apmdomain: `dropped-data` |
| Compute Cloud at Customer | `ccatc` | cccinfrastructure: `service_logs` |
| Content Delivery Network | `contentdeliverynetwork` | cdnsite: `access`, `error` |
| Data Flow | `dataflow` | dataflowcomputecluster: `dl_dgnstc`; dataflowsqlendpoint: `sqlep_dgnstc`; dataflowapplication: `diagnostic` |
| Data Integration Service | `dataintegration` | disworkspace: `disworkspacelogs` |
| Data Science | `datascience` | datasciencepipeline: `pipelinerunlog` |
| Data Science - ML Applications | `datascience-mlapp` | datasciencemlappimpl: `access_logs` |
| GoldenGate | `goldengate` | goldengatedeployment: `process_logs`, `error_logs`, `restapi_logs`; goldengatepipeline: `critical_events` |
| Hosted Deployment | `genai-hosted-deployment-prod` | generativeaihostedapplication: `genai-hosted-deployment-log` |
| Lustre File Service | `lustrefileservice` | lustrefilesystem: `object-sync-logs`, `jobstats`, `maintenance-window-logs` |
| Media Flow | `mediaflow` | mediaworkflow: `execution` |
| OCI Cache | `oci-cache` | rediscluster: `oci-cache-engine-logs` |
| PostgreSQL | `postgresql` | postgresqldbsystem: `postgresql_database_logs` |
| WAA Service | `waa` | webappacceleration: `all` |
| Work Engine | `workengine` | workflowgroup: `execution` |
