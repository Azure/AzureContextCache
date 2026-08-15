<div align="center">

# Azure Context Cache — Quickstart

**Turn on explicit prompt caching for your Azure OpenAI endpoints with a single click.**

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fkraman-msft-eng%2FAzureContextCache%2Fmain%2Fazuredeploy.json/createUIDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2Fkraman-msft-eng%2FAzureContextCache%2Fmain%2FcreateUiDefinition.json)
[![Visualize](https://raw.githubusercontent.com/Azure/azure-quickstart-templates/master/1-CONTRIBUTION-GUIDE/images/visualizebutton.svg?sanitize=true)](https://armviz.io/#/?load=https%3A%2F%2Fraw.githubusercontent.com%2Fkraman-msft-eng%2FAzureContextCache%2Fmain%2Fazuredeploy.json)

*Launch region: **Central US** · Preview*

</div>

---

## What is explicit context caching?

Modern LLM applications resend the **same large prefix** on every call — a system prompt, a tool catalog, a multi-page document, a few-shot rubric, a long conversation history. The model re-tokenizes and re-attends to that prefix every single time. You pay full input-token price for content that never changes.

**Explicit context caching** lets you tell the service *"this prefix is stable — keep it warm."* The provider stores the tokenized, pre-attended representation of that prefix and, on subsequent requests that begin with the same content, reuses it. The result:

- **Lower latency** — the cached prefix skips re-tokenization and prefill.
- **Lower cost** — cached input tokens are billed at a steep discount.
- **Higher throughput** — freed compute means more concurrent requests at the same capacity.

Unlike implicit (best-effort) caching that some endpoints do opportunistically, **explicit** caching is *contractual*: you create a named cache container, you tell the deployment to use it, and your application controls the lifetime.

### How Azure delivers it

Azure exposes explicit caching through the Storage resource provider — **`Microsoft.Storage`** — that lives **in your subscription, in your region, under your RBAC**. An Azure OpenAI deployment opts in by setting a single property, `properties.contextCacheContainerId`, on the deployment resource. Once linked, every chat/completion request sent to that deployment automatically benefits from the cache — no SDK changes, no extra headers.

| Concept | Azure resource |
|---|---|
| Cache **namespace** for an org/team | `Microsoft.Storage/contextCaches` |
| Cache **storage unit** for a specific model | `Microsoft.Storage/contextCaches/contextCacheContainers` |
| **AOAI deployment** that uses the cache | `Microsoft.CognitiveServices/accounts/deployments` with `properties.contextCacheContainerId` |

This quickstart packages all three (plus the AOAI account itself) into one ARM template so you can be sending cache-aware requests in about two minutes.

---

## Architecture

```mermaid
flowchart LR
    classDef app    fill:#0b3d91,stroke:#0b3d91,color:#ffffff
    classDef aoai   fill:#107c10,stroke:#0b5a0b,color:#ffffff
    classDef cache  fill:#5c2d91,stroke:#3b1c5c,color:#ffffff
    classDef rg     fill:#f5f5f5,stroke:#888,color:#222,stroke-dasharray: 4 3

    User["🧑‍💻 Your application<br/>(OpenAI SDK · Responses API)"]:::app

    subgraph SUB["Your Azure subscription"]
        direction TB
        subgraph RG["Resource group · Central US"]
            direction LR

            subgraph AOAIBOX["☁️ Azure OpenAI account"]
                AOAI["Microsoft.CognitiveServices/accounts<br/>kind = OpenAI · SKU S0"]:::aoai
                DEP["Deployment<br/><b>context-cache-deployment</b><br/>model gpt-5.4 · 2026-03-05-contextcache"]:::aoai
                AOAI --- DEP
            end

            subgraph CACHEBOX["⚡ Azure Context Cache"]
                ACC["Microsoft.Storage/contextCaches<br/>kind = Regional"]:::cache
                CONT["Container<br/><b>default-container</b><br/>model gpt-5.4 · TTL 7d"]:::cache
                ACC --- CONT
            end

            DEP -. "properties.<br/>contextCacheContainerId" .-> CONT
        end
    end

    User -- "POST /responses<br/>(unchanged API)" --> DEP
    DEP == "cached prefix<br/>hit / miss" ==> CONT

    class RG rg
    class SUB rg
```

**Request path under the cover**

1. Your app calls the AOAI deployment endpoint exactly as it does today (Responses API).
2. The deployment, because `properties.contextCacheContainerId` is set, consults the linked Context Cache container for a matching prefix.
3. On a **hit**, the cached tokenized/pre-attended state is reused; only the suffix (your new turn) is processed end-to-end. You are billed for cached input tokens at the discounted rate.
4. On a **miss**, the deployment processes the full prompt normally and writes the prefix into the container for future requests, respecting the container's `timeToLive`.

The cache container lives in **your** subscription so you control isolation, region residency, TTL, and lifecycle — and you can swap models or rotate cache contents without touching the AOAI account.

---

## One-click deploy

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fkraman-msft-eng%2FAzureContextCache%2Fmain%2Fazuredeploy.json/createUIDefinitionUri/https%3A%2F%2Fraw.githubusercontent.com%2Fkraman-msft-eng%2FAzureContextCache%2Fmain%2FcreateUiDefinition.json)

The button opens the Azure Portal **Custom deployment** blade pre-loaded with [`azuredeploy.json`](azuredeploy.json). You only need to pick:

| Field | Notes |
|---|---|
| **Subscription** | Any subscription where the preview features below are registered. |
| **Resource group** | New or existing; the four resources will be created here. |
| **Region** | The resource group's region. Pick **Central US** (the launch region) or `swedencentral`. All four resources inherit this location automatically. |
| **Name prefix** | 3–12 lowercase letters/digits. Used to derive `<prefix>-aoai` and `<prefix>-cache`. A unique value is suggested for you. |
| **Existing AOAI account name** | *Optional.* Leave **empty** to create a new AOAI account (requires S0 account quota in the chosen region). Set to the name of an existing AOAI account in the same resource group to **reuse it** — only the cache + linked deployment will be created. |

Click **Review + create → Create**. When it finishes, the deployment **Outputs** tab gives you the AOAI endpoint, deployment name, and the cache container resource id.

### Prerequisite (once per subscription)

The preview features below must be `Registered` before the deployment can succeed. You only need to do this **one time** per subscription:

```bash
az provider register --namespace Microsoft.Storage
az feature  register --namespace Microsoft.CognitiveServices --name OpenAI.ContextCacheAllowed
```

Both features are **gated** — if a status stays `Pending` for more than a few minutes, email **azurecontextcacherp@microsoft.com** for approval. A convenience script is included:

```powershell
./scripts/register-providers.ps1 -SubscriptionId <your-sub-id>
```

### Run the all-in-one quickstart on macOS

Install PowerShell 7, Azure CLI, and Python 3, then run the same cross-platform script from a `pwsh` terminal:

```bash
brew install --cask powershell
brew install azure-cli python

az login
pwsh -File ./scripts/quickstart.ps1 \
    -SubscriptionId <your-sub-id> \
    -ResourceGroup <your-resource-group>
```

The script accepts the same parameters on Windows and macOS. It creates an isolated Python virtual environment and runs the demo with Azure AD authentication; no API key is required.

### Required Azure access

The simplest option is to give the deploying customer **Owner** on the target subscription for the deployment window. Owner covers resource-group creation, provider/feature registration, resource deployment, and the role assignment created by this template. Remove or reduce that access after validation.

For a least-privilege customer deployment, split the work:

1. A subscription administrator registers `Microsoft.Storage`, `Microsoft.CognitiveServices`, and the gated `Microsoft.CognitiveServices/OpenAI.ContextCacheAllowed` feature, and creates the target resource group.
2. At the target **resource-group scope**, grant the customer **Contributor** plus **Role Based Access Control Administrator**.
3. The customer runs `quickstart.ps1 -SkipPrerequisiteRegistration` against that existing resource group. This avoids subscription-level checks that a resource-group-scoped identity may not be allowed to read.

The two resource-group roles are both required by the current template:

| Role | Why it is needed |
|---|---|
| **Contributor** | Creates the Azure OpenAI account/deployment, Context Cache account/container, and ARM deployment record. |
| **Role Based Access Control Administrator** | Creates the `Cognitive Services OpenAI User` role assignment used by the keyless demo. `Contributor` explicitly cannot create role assignments. |

Provider registration requires the provider's `/register/action` permission at subscription scope; built-in **Contributor** and **Owner** include it. Preview-feature registration is also subscription-scoped and may additionally require Microsoft allow-list approval. Email **azurecontextcacherp@microsoft.com** if `OpenAI.ContextCacheAllowed` remains `Pending`.

After deployment, a person or workload calling the model with Microsoft Entra ID needs **Cognitive Services OpenAI User** on the Azure OpenAI account. The template grants it automatically to the deploying user when it creates a new account; the quickstart attempts the same grant when reusing an existing account.

RBAC alone does not guarantee deployment success. Confirm that the subscription has Azure OpenAI S0/model capacity for the selected region and is approved for the Context Cache preview before the customer session.

---

## What gets created

| # | Resource | Type | Defaults |
|---|---|---|---|
| 1 | Azure OpenAI account | `Microsoft.CognitiveServices/accounts` | kind `OpenAI`, SKU `S0`, public access on |
| 2 | Context Cache account | `Microsoft.Storage/contextCaches` | `accountKind = Regional` |
| 3 | Cache container | `Microsoft.Storage/contextCaches/contextCacheContainers` | model `gpt-5.4`, provider `OpenAI`, `timeToLive = 7d` |
| 4 | AOAI deployment **linked to (3)** | `Microsoft.CognitiveServices/accounts/deployments` (api `2026-03-15-preview`) | `Standard` / capacity `100`, model `gpt-5.4` v `2026-03-05-contextcache`, `contextCacheContainerId` pre-wired |

All four are created in a single ARM deployment, in the same region, in the resource group you pick. No portal click-through, no follow-up CLI.

---

## Using the cached deployment from your app

Nothing changes in your client code. Point the Azure OpenAI **Responses API** at the deployment created above and the cache is consulted transparently — every request whose `input` begins with the same stable prefix gets a hit.

```python
from openai import AzureOpenAI

client = AzureOpenAI(
    azure_endpoint = "<azureOpenAIEndpoint from outputs>",
    api_key        = "<your AOAI key>",
    api_version    = "2026-03-15-preview",
)

LONG_STABLE_SYSTEM_PROMPT = """You are an expert support agent for Contoso Cloud...
<thousands of tokens of stable instructions, tool catalog, few-shot examples>"""

resp = client.responses.create(
    model        = "context-cache-deployment",   # the AOAI deployment name
    instructions = LONG_STABLE_SYSTEM_PROMPT,    # cached prefix — keep byte-identical across calls
    input = [
        {
            "role": "user",
            "content": [
                {"type": "input_text", "text": user_turn},  # the only part that varies
            ],
        },
    ],
)

print(resp.output_text)
print("cached input tokens:", resp.usage.input_tokens_details.cached_tokens)
```

Equivalent raw REST call:

```http
POST {azureOpenAIEndpoint}/openai/v1/responses?api-version=2026-03-15-preview
Authorization: Bearer <token>
Content-Type: application/json

{
  "model": "context-cache-deployment",
  "instructions": "<LONG_STABLE_SYSTEM_PROMPT>",
  "input": [
    { "role": "user", "content": [{ "type": "input_text", "text": "<user turn>" }] }
  ]
}
```

The longer and more stable your prefix, the larger the savings.

> **Tip:** put the stable content in `instructions` (or as the leading items of `input`) and the volatile per-turn content at the **end**. Caching matches on the request **prefix**, so any byte change near the front invalidates the hit. Watch `usage.input_tokens_details.cached_tokens` on the response to confirm you are getting hits.

### Validate end-to-end with the included demo

A runnable Python sample lives under [`demo/`](demo/) — the same **AI Code Reviewer** workload used in the [contextCacheDemo](https://github.com/kraman-msft-eng/contextCacheDemo) reference (Step 5: remote prompt cache, warm). It sends 6 PR-review requests through the Responses API and prints per-call `cached_tokens` + latency so you can see the cache kick in on call #2.

```powershell
cd demo
python -m venv .venv ; .\.venv\Scripts\Activate.ps1
pip install -r requirements.txt

$env:AOAI_ENDPOINT   = "<azureOpenAIEndpoint from deployment outputs>"
$env:AOAI_DEPLOYMENT = "context-cache-deployment"
$env:AOAI_API_KEY    = "<your aoai key>"

python code_reviewer_demo.py --runs 6
```

Expected: call #1 cold (`cached_tokens ≈ 0`, ~8 s), calls #2..6 warm (`cached_tokens ≈ 2.4K`, ~2 s). See [`demo/README.md`](demo/README.md) for the full sample output.

---

## Customization

| To change | Edit |
|---|---|
| Region | Pick a different **Resource group** region when deploying — resources use `[resourceGroup().location]` (`centralus` is the launch region; `swedencentral` is also supported) |
| Model / version | `modelName`, `modelVersion` variables in [`azuredeploy.json`](azuredeploy.json) or [`bicep/main.bicep`](bicep/main.bicep) |
| TTL, SKU, capacity | Same variables block |
| Use an **existing** AOAI account instead of creating a new one | Delete the AOAI account resource and reference an existing one as the deployment's parent — see [`bicep/main.bicep`](bicep/main.bicep) for the pattern |

A pure CLI flow is also provided:

```powershell
./scripts/deploy.ps1 -ResourceGroup rg-cc-demo                     # ARM JSON
./scripts/deploy.ps1 -ResourceGroup rg-cc-demo -UseBicep           # Bicep
```

The script uses ARM template-level validation as a temporary workaround for a
private-preview preflight issue. If you deploy the template directly with Azure
CLI, include the same validation setting:

```powershell
az deployment group create `
  --resource-group rg-cc-demo `
  --template-file azuredeploy.json `
  --validation-level Template
```

---

## Repository layout

```
.
├── azuredeploy.json              # Single all-in-one ARM template (Deploy-to-Azure target)
├── azuredeploy.parameters.json   # Example parameter file
├── bicep/
│   ├── main.bicep                # Bicep equivalent
│   └── main.bicepparam
├── prereqs/
│   ├── assign-reader-role.json   # Optional: Reader for CSRP at sub scope (advanced)
│   └── assign-reader-role.bicep
├── demo/
│   ├── code_reviewer_demo.py     # End-to-end Responses-API validation sample
│   ├── system_prompt.md          # ~2.4K-token stable prefix
│   └── diffs/                    # PR diffs used as the variable tail
├── scripts/
│   ├── register-providers.ps1    # One-time feature registration
│   └── deploy.ps1                # Convenience CLI wrapper
└── .github/workflows/validate.yml
```

---

## Troubleshooting

| Symptom | Resolution |
|---|---|
| `FeatureNotRegistered` on deploy | Run the three `az feature register` commands above and wait until each reports `Registered`. Email azurecontextcacherp@microsoft.com if state stays `Pending`. |
| `LocationNotAvailableForResourceType` | Only `centralus` (launch) and `swedencentral` are supported today. |
| `InvalidResourceName` | `namePrefix` must be 3–12 lowercase letters/digits. |
| `The context cache container could not be found or accessed` during preflight validation | Deploy with `az deployment group create ... --validation-level Template`, or use `scripts/deploy.ps1`, which applies this temporary private-preview workaround automatically. |
| Cache appears not to be used (no latency / cost improvement) | Confirm your prefix is **byte-identical** across requests, longer than a few hundred tokens, and that traffic is hitting the deployment created by this template (not a sibling deployment without `contextCacheContainerId`). |
| Need to unlink the cache later | PUT the same deployment with `properties.contextCacheContainerId` omitted (keep `sku` and `model` identical). |

---

<div align="center">
<sub>Built for the Azure Context Cache preview · Feedback: <a href="mailto:azurecontextcacherp@microsoft.com">azurecontextcacherp@microsoft.com</a></sub>
</div>
