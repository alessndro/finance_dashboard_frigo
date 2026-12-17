# Exact dashboard: infrastructuur (Terraform, GCP)

```
Gebruiker (kantoor-IP) ──HTTPS──> Load balancer
                                    ├─ Cloud Armor: IP niet op allowlist → 403
                                    ├─ IAP: niet ingelogd met Entra (jullie tenant) → login
                                    └─> Cloud Run "dashboard" (alleen via LB bereikbaar)
                                           └─ leest gs://<project>-exact-data/latest.json

Cloud Scheduler 07:00 ──> Cloud Run job "exact-sync" ──> Exact Online API
                               ├─ token-keten in Secret Manager (roteert elke run)
                               └─ schrijft latest.json + archive/YYYY-MM-DD.json
```

De browser praat nooit met Exact en ziet nooit een Exact-token. Een paginaweergave kost **0** Exact-calls.

## Waarom niet Firebase Hosting

Firebase Hosting is een publieke CDN zonder IP-allowlist en zonder IAP. Je kunt daar niet afdwingen "alleen vanaf kantoor-IP". Een IP-check in app-code achter Firebase Hosting leunt op `X-Forwarded-For`, en die is te vervalsen. Daarom: Cloud Run + HTTPS load balancer + Cloud Armor (IP) + IAP (login). Dat kost ongeveer € 20–25 per maand extra (load balancer plus Cloud Armor-policy).

## Exact Online: limieten en wat het betekent voor dit ontwerp

| Regel | Waarde | Gevolg in dit ontwerp |
|---|---|---|
| Rate limit | 60 calls/minuut, 5.000/dag, per app per administratie | Eén sync per dag gebruikt er tientallen. Ruim binnen het budget. |
| Parallelle calls | Niet toegestaan | `task_count = 1`, `parallelism = 1`, sync doet calls na elkaar |
| Foutbudget | Max. 10 fouten (400/401/403/404) per endpoint per uur | Geen retries in een lus. Bij een fout stopt de job en gaat er een alert uit. |
| Access token | 600 s geldig. Nieuwe aanvragen kan pas na 570 s. | Sla het access token + `expires_at` op en hergebruik het. `max_retries = 0`. |
| Refresh token | Roteert bij elk gebruik. Het oude token is daarna ongeldig. Ongebruikt vervalt het na 30 dagen. | Sla het nieuwe token **direct** op als nieuwe Secret Manager-versie, vóór de data-calls. De dagelijkse run houdt de keten levend. Faalt de job, dan komt er een alert. |
| Paginering | 60 per pagina; bulk/sync-endpoints 1.000 | Gebruik `/bulk/` of `/sync/` endpoints met `$select` |
| App-review | Zonder review kan de app alleen het eigen Exact-account koppelen | Voor intern gebruik prima. Geen App Store-review nodig. |

Bronnen (geen officiële Exact-pagina; de Exact-kennisbank zit achter een login, dus controleer de getallen daar): [Apideck guide](https://www.apideck.com/blog/guide-to-exact-online-api-integration), [maesn](https://www.maesn.com/blog/how-to-integrate-with-exact-online/), [Invantive over de refresh-token-keten](https://forums.invantive.eu/t/exact-online-error-message-old-refresh-token-used/2903), [Exact KB: API limits](https://support.exactonline.com/community/s/knowledge-base#All-All-DNO-Simulation-gen-apilimits).

### Contract voor de sync job (code nog te bouwen)

1. Zet een lock met `ifGenerationMatch=0` op `gs://…/locks/sync.lock`. Bestaat de lock al, dan stoppen (er draait al een run).
2. Lees het token-JSON uit Secret Manager (`TOKEN_SECRET`, versie `latest`).
3. Is het access token nog minstens 60 s geldig? Gebruik het. Zo niet: refresh het, schrijf **meteen** een nieuwe versie met het nieuwe refresh token, en schakel de oude versie uit.
4. Haal de KPI's op, sequentieel, via bulk/sync-endpoints met `$select`. Lees de `X-RateLimit-*`-headers. Krijg je een 429, wacht dan tot de reset en probeer het hoogstens één keer opnieuw.
5. Schrijf `archive/YYYY-MM-DD.json` en daarna `latest.json`.
6. Verwijder de lock. Log een fout met `severity=ERROR`, dan gaat de alert af.

## Securitymaatregelen (samenvatting)

- **Geen sleutels in GitHub.** GitHub Actions krijgt toegang via Workload Identity Federation (OIDC). Alleen exact deze repo (naam + owner-id) mag inloggen. `apply` kan alleen vanuit de GitHub Environment `production`, en daar staat een verplichte reviewer op.
- **Geen secrets in Terraform of Git.** Exact client id/secret en tokens zet je er met de hand in via `gcloud`. Terraform beheert alleen de lege secrets en de IAM.
- **Uitzondering:** het Entra client secret moet Terraform lezen om de Identity Platform-provider aan te maken. Daardoor staat het in de state. De state-bucket is versleuteld, niet publiek en alleen voor de deploy-identiteiten en admins.
- **IP-allowlist** met Cloud Armor aan de rand, vóór IAP. `0.0.0.0/0` wordt geweigerd door validatie.
- **Login** alleen via jullie Entra-tenant. De issuer is vastgezet op de tenant-id, dus er is geen "elk Microsoft-account". Email/wachtwoord, telefoon en anoniem staan uit.
- **Let op:** IAP met externe identiteiten gebruikt **geen** IAM-autorisatie. Iedereen die in jullie tenant kan inloggen op deze app, komt erin. Beperk dat daarom in Entra: zet *Assignment required = Yes* en wijs één beveiligingsgroep toe. De app checkt daarnaast de IAP-JWT en het e-maildomein.
- **Cloud Run dashboard:** ingress staat op "internal + load balancer", dus de `*.run.app`-URL is dicht. Alleen IAP heeft `run.invoker`.
- **Least privilege per component:** sync schrijft data en roteert alleen het token-secret. Het dashboard leest alleen. Scheduler mag alleen de job starten.
- **Data:** bucket met `public_access_prevention = enforced`, versioning, data in `europe-west4`, geen CDN, `Cache-Control: no-store`, HSTS, TLS 1.2+.
- **Audit en alerts:** data-access-logs op Storage, Secret Manager en IAP. Er gaat een alert uit als de sync faalt en als iemand anders dan de sync job de Exact-secrets leest.

## Eenmalige setup (volgorde)

1. **GCP-project** met billing. Lokaal: `gcloud auth application-default login` (je eigen account, geen sleutelbestand).
2. **Bootstrap:** `cd bootstrap && cp terraform.tfvars.example terraform.tfvars`, invullen, `terraform init && terraform apply`. Zet daarna het `backend "gcs"`-blok aan en draai `terraform init -migrate-state`.
3. **GitHub:** maak een repository-variable `GCP_WIF_PROVIDER`, `GCP_PLAN_SA` en `TF_STATE_BUCKET`. Maak de environment `production` met jezelf als verplichte reviewer en environment-variable `GCP_APPLY_SA`. Zet branch protection op `main`.
4. **Entra (Azure portal):** maak een app registration. Redirect URI: `https://<project-id>.firebaseapp.com/__/auth/handler`. Maak een client secret. Zet bij de Enterprise app *Assignment required = Yes* en wijs de groep toe. Optioneel (Entra P1): een Conditional Access-policy met MFA en een named location voor kantoor-IP's.
5. **Eerste apply en secrets vullen:** zet in `infra/prod.tfvars` (kopie van `prod.tfvars.example`) `enable_microsoft_login = false` en apply via een PR naar `main`. Vul daarna de secrets:
   ```
   printf '%s' "<entra-secret>" | gcloud secrets versions add entra-oidc-client-secret --data-file=-
   printf '%s' "<exact-client-id>" | gcloud secrets versions add exact-client-id --data-file=-
   printf '%s' "<exact-client-secret>" | gcloud secrets versions add exact-client-secret --data-file=-
   ```
   Zet daarna `enable_microsoft_login = true` en apply opnieuw.
6. **IAP-loginpagina:** Console → Security → Identity-Aware Proxy → backend `dashboard-backend` → *Use external identities* → *Create a login page for me* → provider `oidc.entra`. Zet de URL in `iap_login_page_uri` en draai apply opnieuw.
7. **Exact-koppeling (eenmalig, en opnieuw als de token-keten breekt):** registreer een app in het Exact App Center. Redirect URI: `https://<domain>/oauth/callback`. Autoriseer met een **apart Exact-account met alleen leesrechten**: het token krijgt precies de rechten van die gebruiker. Wissel de code binnen 3 minuten om en zet de token-JSON in `exact-oauth-token`. De code staat ook kort in de load-balancer-logs. Hij is eenmalig te gebruiken en vervalt na 3 minuten, dus dat is acceptabel.
8. **DNS:** A-record van het domein naar de output `lb_ip`. Het certificaat kan tot 60 minuten nodig hebben.

## Restrisico's waar je bewust voor kiest

- **Wie een PR kan openen, kan code draaien met de plan-identiteit.** Die heeft `roles/viewer` en kan het Entra-secret lezen. Houd schrijfrechten op de repo daarom klein (alleen jij), en zet branch protection aan.
- **Thuiswerken:** buiten de IP-allowlist werkt het dashboard niet. Wil je dat wel, dan moeten mensen via de bedrijfs-VPN met een vast uitgaand IP. Zet de allowlist niet open.
- **Tijdelijk: Exact gekoppeld met een persoonlijk account.** Het token heeft dan al jouw rechten, inclusief schrijven en boeken. Lekt het token uit, dan kan iemand daarmee alles wat jij in Exact kunt. Daarnaast breekt de koppeling als jouw account wordt geblokkeerd of als je je wachtwoord of MFA reset. *Vervolgstap:* maak een aparte Exact-gebruiker met alleen leesrechten en doe stap 7 opnieuw met die gebruiker.
- **Breekt de Exact-token-keten** (de job faalt langer dan 30 dagen, of er draaien twee refreshes tegelijk), dan moet je stap 7 opnieuw doen. De alert maakt dat zichtbaar.

## Bekende open punten

- De code voor de sync job en het dashboard staat nog niet in deze repo. De Terraform verwacht twee container-images.
- `terraform validate` is geslaagd met google-provider 6.50. Een echte `plan` of `apply` is nog niet gedraaid. Er is nog geen project gekoppeld.
- De IAP-loginpagina wordt via de console aangemaakt en valt buiten Terraform.
