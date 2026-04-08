# CI/CD Stack Automatizada

Stack completa de CI/CD com Jenkins, SonarQube, Docker Registry e Portainer — totalmente automatizada e integrada.

## Arquitetura

```
┌─────────────┐     ┌─────────────┐     ┌─────────────┐     ┌─────────────┐
│   Jenkins    │────▶│  SonarQube  │     │  Registry   │     │  Portainer  │
│  :8080       │     │  :9000      │     │  :5000      │     │  :9443      │
│              │────▶│             │     │  UI :8082   │     │             │
│  Build/Test  │     │  Análise    │     │  Imagens    │     │  Deploy     │
└──────┬───────┘     └─────────────┘     └──────▲──────┘     └──────▲──────┘
       │                                        │                    │
       │            docker build & push         │    deploy stack    │
       └────────────────────────────────────────┴────────────────────┘
```

## Serviços

| Serviço | Container | Porta | Descrição |
|---------|-----------|-------|-----------|
| Jenkins | jenkins | 8080, 50000 | Build, test, pipeline CI/CD |
| SonarQube | sonarqube | 9000 | Análise de qualidade de código |
| PostgreSQL | sonar-db | 5432 (interno) | Banco de dados do SonarQube |
| Docker Registry | registry | 5000 | Armazenamento de imagens Docker |
| Registry UI | registry-ui | 8082 | Interface visual do Registry |
| Portainer | portainer | 9443, 8000 | Gerenciamento e deploy de containers |

## Início Rápido

### Windows (PowerShell 5.1+)
```powershell
# 1. Subir toda a stack (build + inicialização automática)
.\start.ps1

# 2. Parar
.\stop.ps1          # manter volumes
.\stop.ps1 -v       # remover volumes (reset completo)
```

### Linux / macOS
```bash
chmod +x start.sh stop.sh scripts/*.sh
./start.sh
./stop.sh            # manter volumes
./stop.sh -v         # remover volumes
```

### Acessar os serviços

| Serviço | URL | Credenciais |
|---------|-----|-------------|
| Jenkins | http://localhost:8080 | admin / admin@cicd2024 |
| SonarQube | http://localhost:9000 | admin / sonar@cicd2024 |
| Registry UI | http://localhost:8082 | — |
| Portainer | https://localhost:9443 | admin / portainer@cicd2024 |

> **Nota SonarQube:** No primeiro acesso pela UI, o SonarQube pode pedir para trocar a senha padrão.
> Faça login com `admin` / `admin` e defina a nova senha como `sonar@cicd2024`.
> Nos próximos deploys (após `.\stop.ps1 -v` + `.\start.ps1`), o script de inicialização
> troca a senha automaticamente via API.

## O que o script de inicialização faz automaticamente

O `start.ps1` / `start.sh` executa 8 etapas validadas:

| Etapa | O que faz | Validação |
|-------|-----------|-----------|
| 1 | Aguarda SonarQube ficar operacional | Verifica `/api/system/status` = UP |
| 2 | Troca senha padrão do SonarQube | Testa autenticação com nova senha |
| 3 | Gera token de análise para o Jenkins | Revoga token antigo, gera novo, salva no `.env` |
| 4 | Cria webhook SonarQube → Jenkins | Quality Gate callback |
| 5 | Recria Jenkins para carregar token | Aguarda Jenkins voltar e confirma |
| 6 | Configura Portainer (admin, endpoint, registry) | Valida login e endpoints |
| 7 | Valida integração Jenkins ↔ SonarQube | Testa token + credencial no Jenkins |
| 8 | Validação final de todos os 6 serviços | Testa cada serviço individualmente |

Se qualquer etapa crítica falhar, o script para e mostra o erro.

## Registrar um Projeto

### Windows (PowerShell)
```powershell
# Backend (Java, Python, Node, .NET, Go)
.\scripts\register-project.ps1 meu-api https://github.com/user/meu-api.git backend

# Frontend (React, Vue, Angular, Next.js)
.\scripts\register-project.ps1 meu-app https://github.com/user/meu-app.git frontend
```

### Linux / macOS
```bash
./scripts/register-project.sh meu-api https://github.com/user/meu-api.git backend
./scripts/register-project.sh meu-app https://github.com/user/meu-app.git frontend
```

> Se o projeto já existe no Jenkins, o script atualiza a configuração ao invés de falhar.

### Preparar o repositório

1. Copie o template de pipeline para a **raiz** do seu repositório como `Jenkinsfile`:
   - Backend: `pipelines/templates/Jenkinsfile.backend` → `Jenkinsfile`
   - Frontend: `pipelines/templates/Jenkinsfile.frontend` → `Jenkinsfile`

2. Faça `git push`

3. Acesse o Jenkins e clique em **"Build Now"** no job do projeto

> **Importante:** O Jenkins lê o `Jenkinsfile` direto do repositório Git, não do template local.
> Se atualizou o template, copie novamente para o repositório e faça push.

## Linguagens Suportadas

| Tipo     | Linguagem/Framework | Detecção Automática |
|----------|--------------------|--------------------|
| Backend  | Java (Maven)       | `pom.xml`          |
| Backend  | Java (Gradle)      | `build.gradle`     |
| Backend  | Python             | `requirements.txt` |
| Backend  | Node.js            | `package.json`     |
| Backend  | .NET               | `*.csproj`         |
| Backend  | Go                 | `go.mod`           |
| Frontend | React              | `react` em deps    |
| Frontend | Vue                | `vue` em deps      |
| Frontend | Angular            | `@angular/core`    |
| Frontend | Next.js            | `next` em deps     |
| Frontend | Svelte             | `svelte` em deps   |

## Pipeline (Fluxo)

```
Build Now (manual) → Build & Test → SonarQube Analysis → Quality Gate
    → Docker Build → Push Registry → Deploy via Portainer
```

Cada pipeline:
1. **Detecta a linguagem/framework** automaticamente pelos arquivos do projeto
2. **Build & Test** — executa build e testes unitários com cobertura
3. **SonarQube** — envia código para análise de qualidade
4. **Quality Gate** — aguarda aprovação do SonarQube (falha o build se não passar)
5. **Docker Build & Push** — cria imagem e envia ao Registry (branches main/master/develop)
6. **Deploy** — faz deploy automático via API do Portainer (branches main/master)

### Deploy via Portainer — Detecção automática

O pipeline detecta automaticamente:
- **Porta** — lê `EXPOSE` do Dockerfile (suporta valor direto ou `ARG` com default)
- **Variáveis de ambiente** — se o projeto tiver `.env`, injeta todas as variáveis no container
- **Dockerfile** — se não existir, gera um automaticamente para a linguagem detectada

Exemplo: um projeto com `EXPOSE ${APP_PORT}`, `ARG APP_PORT=8083` e `.env` com `APP_PORT=8083`
será deployado na porta `8083` com todas as variáveis do `.env`.

## Estrutura do Projeto

```
├── docker-compose.yml          # Stack principal (6 serviços)
├── .env                        # Variáveis e tokens (gerados automaticamente)
├── start.ps1 / start.sh        # Iniciar tudo (Windows / Linux)
├── stop.ps1 / stop.sh          # Parar tudo (Windows / Linux)
├── jenkins/
│   ├── Dockerfile              # Jenkins customizado (Docker CLI, Maven, Node, Python, .NET, SonarScanner)
│   ├── plugins.txt             # Plugins Jenkins (CasC, SonarQube, Docker, Blue Ocean)
│   └── casc/
│       └── jenkins.yaml        # Configuration as Code (credenciais, SonarQube, folders)
├── pipelines/
│   └── templates/
│       ├── Jenkinsfile.backend # Pipeline backend genérico (multi-linguagem)
│       └── Jenkinsfile.frontend# Pipeline frontend genérico (multi-framework)
├── nginx/
│   └── default.conf            # Config nginx para SPAs (try_files, gzip, cache)
└── scripts/
    ├── init.ps1 / init.sh              # Inicialização automática (8 etapas validadas)
    └── register-project.ps1 / .sh      # Registrar projeto no Jenkins via API
```

## Comandos Úteis

```powershell
# Ver logs de um serviço
docker compose logs -f jenkins
docker compose logs -f sonarqube

# Status dos containers
docker compose ps

# Reiniciar serviço específico
docker compose restart jenkins

# Re-executar apenas a inicialização (sem rebuild)
.\scripts\init.ps1       # Windows
./scripts/init.sh         # Linux

# Reset completo (remove tudo e recria do zero)
.\stop.ps1 -v            # Windows
./stop.sh -v              # Linux
```

## Troubleshooting

### SonarQube não aceita login na UI
No primeiro acesso, o SonarQube exige troca de senha pela interface web.
Use `admin` / `admin` e defina `sonar@cicd2024` como nova senha.
Nos próximos `.\stop.ps1 -v` + `.\start.ps1`, o script troca automaticamente.

### Pipeline falha com "Not authorized" no SonarQube
O token pode estar desatualizado. Execute:
```powershell
.\scripts\init.ps1    # Regenera token e recria Jenkins
```

### Pipeline falha com "Linguagem detectada: null"
O `Jenkinsfile` no repositório está desatualizado. Copie novamente o template
`pipelines/templates/Jenkinsfile.backend` para a raiz do repositório e faça push.
A versão correta usa `DETECTED_LANG` (variável Groovy), não `env.LANG` (conflita com Linux).

### Docker push falha com "no such host"
O pipeline usa `localhost:5000` para push (não `registry:5000`), porque o Docker CLI
dentro do Jenkins usa o daemon do host via socket. Verifique que o `Jenkinsfile` no
repositório tem `def REGISTRY = 'localhost:5000'`.

### Deploy via Portainer falha com "Expecting value"
O Portainer usa HTTPS. Verifique que o `Jenkinsfile` no repositório tem
`https://portainer:9443` (não `http://`).

### Warnings de clock no SonarQube (Windows)
```
absolute clock went backwards / timer thread slept for Xms
```
São warnings do ElasticSearch causados por clock drift do WSL2 no Docker Desktop Windows.
**Não afetam o funcionamento** — o SonarQube opera normalmente.

### SonarQube demora para iniciar
O SonarQube pode levar 2-3 minutos para ficar operacional.
O script `init` aguarda automaticamente até o serviço responder.

### vm.max_map_count (Linux)
Se o SonarQube falhar no Linux, execute:
```bash
sudo sysctl -w vm.max_map_count=524288
```

### Portainer falha no login após reset
Se o Portainer não aceitar login após `.\stop.ps1 -v`, garanta que os volumes foram removidos:
```powershell
docker volume ls | findstr portainer    # deve retornar vazio
```
Se o volume persistir, remova manualmente:
```powershell
docker volume rm jenkis_sonar_portainer_data
```

### Dockerfile com imagem obsoleta
Se o build falhar com `manifest unknown`, a imagem base do Dockerfile está obsoleta.
Exemplo: `openjdk:17-slim-buster` não existe mais. Use `eclipse-temurin:17-jre-alpine`.

## Notas Técnicas

### PowerShell 5.1 e curl.exe
Os scripts usam `curl.exe` nativo do Windows (não o alias do PowerShell) para evitar
incompatibilidades. Cuidados específicos do PowerShell 5.1:
- `%{http_code}` do curl precisa estar entre aspas simples (`'%{http_code}'`)
- JSON enviado via `-d` precisa de backslash-escaped quotes (`'{\"key\":\"val\"}'`)

### Tokens compartilhados
O token do SonarQube é gerado automaticamente pelo `init`, salvo no `.env`,
e injetado no Jenkins via Configuration as Code (CasC). O Jenkins é **recriado**
(não apenas reiniciado) após a geração para carregar o novo token via variáveis de ambiente.

### Docker Registry
O pipeline usa `localhost:5000` para push (porta mapeada do host), não `registry:5000`
(hostname interno do compose). Isso porque o Docker CLI dentro do Jenkins usa o daemon
do host via socket mount, e o daemon do host não resolve hostnames da rede compose.
O Docker Desktop precisa ter `localhost:5000` configurado como insecure registry.

### Deploy via Portainer
O deploy cria uma stack no Portainer via API. A porta é detectada automaticamente:
1. `EXPOSE 8080` direto no Dockerfile → porta `8080`
2. `EXPOSE ${APP_PORT}` + `ARG APP_PORT=8083` → porta `8083`
3. `.env` com `APP_PORT=8083` → sobrescreve para `8083`

Se o projeto tiver `.env`, todas as variáveis são injetadas como `environment` no container.

## Pré-requisitos

- Docker Desktop (Windows) ou Docker Engine (Linux)
- PowerShell 5.1+ (Windows) ou Bash (Linux)
- curl.exe (já incluso no Windows 10+)
- Portas livres: 8080, 9000, 5000, 8082, 9443
- Mínimo 4GB RAM disponível para os containers
- Docker Desktop: `localhost:5000` configurado como insecure registry
