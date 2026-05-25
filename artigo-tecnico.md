# Engenharia de Plataforma e Automação de CI/CD: Uma Stack Robusta com Jenkins, SonarQube e Portainer

## Introdução

No cenário contemporâneo de engenharia de software, a velocidade de entrega deve caminhar lado a lado com a qualidade e a segurança. O paradigma de **DevOps** evoluiu para a **Engenharia de Plataforma**, onde o foco é criar caminhos pavimentados (*paved roads*) que permitam aos desenvolvedores levar código da concepção à produção com o mínimo de fricção. 

Este artigo detalha uma solução de ponta a ponta, totalmente automatizada e baseada em containers, que consolida ferramentas líderes de mercado em uma infraestrutura resiliente, orquestrada via Docker Compose.

---

## Arquitetura da Solução: O Ecossistema Integrado

A stack é composta por seis serviços fundamentais que cobrem todo o ciclo de vida da aplicação (SDLC). A escolha de rodar tudo em containers garante que o ambiente de CI/CD seja, ele próprio, tratável como código (**Infrastructure as Code - IaC**).

### Componentes e Papéis Críticos:
*   **Jenkins (Orquestrador):** Atua como o cérebro da operação. Utiliza o modelo *Configuration as Code* (JCasC) para eliminar configurações manuais e garantir reprodutibilidade.
*   **SonarQube (Qualidade e Segurança):** Realiza a análise estática (SAST), detectando vulnerabilidades, *code smells* e garantindo a cobertura de testes via *Quality Gates* automáticos.
*   **PostgreSQL:** Persistência robusta para os dados de análise do SonarQube.
*   **Docker Registry & UI:** Um repositório privado para artefatos, essencial para manter a soberania dos dados e imagens da organização.
*   **Portainer (Continuous Deployment):** Facilita a gestão de containers e stacks, servindo como o endpoint para deploys contínuos via API.

```mermaid
graph TD
    subgraph "Ciclo de Desenvolvimento"
    Dev[Desenvolvedor] -->|Git Push| Git[Git Repository]
    end

    subgraph "Pipeline de CI (Jenkins)"
    Git --> Build[Build & Test]
    Build --> SAST[SonarQube Analysis]
    SAST --> QG{Quality Gate}
    end

    subgraph "Entrega e Deploy"
    QG -- Pass --> Package[Docker Build & Push]
    Package --> Registry[Private Registry]
    Registry --> CD[Portainer Deploy]
    end

    QG -- Fail --> Notify[Notificação de Falha]
```

---

## Diferenciais Técnicos e Inovações

### 1. Jenkins Configuration as Code (JCasC) e Imutabilidade
Ao contrário do Jenkins tradicional, onde a configuração é feita via interface gráfica ("ClickOps"), esta stack utiliza o plugin JCasC. Todas as credenciais, definições de nuvem, ferramentas e plugins são definidos em arquivos YAML (`jenkins.yaml`).
*   **Benefício:** Se o servidor Jenkins falhar, ele pode ser recriado em segundos com exatamente a mesma configuração.
*   **Referência:** *Jenkins Configuration as Code Plugin (Jenkins.io)*.

### 2. Automação de Bootstrap (Self-Healing)
A stack implementa um processo de "auto-cura" e auto-configuração via scripts de inicialização (`init.sh`/`init.ps1`). Estes scripts utilizam as APIs REST das ferramentas para:
*   Provisionar tokens de segurança dinamicamente.
*   Configurar Webhooks de integração entre SonarQube e Jenkins.
*   Rotacionar senhas administrativas padrão no primeiro boot.
*   Validar a saúde de cada serviço antes de liberar o pipeline.

### 3. Pipeline Universal com Detecção Heurística
O `Jenkinsfile` implementado utiliza uma lógica de detecção automática. Ele analisa a estrutura do repositório para identificar a tecnologia (Java, Node.js, Python, Go, .NET) e adapta os estágios de build, teste e containerização dinamicamente.

### 4. Detecção Inteligente de Porta e Variáveis de Ambiente
O estágio de deploy implementa uma heurística de três camadas para determinar a porta de exposição do container:
1. **EXPOSE direto** — `EXPOSE 8080` → porta `8080`
2. **EXPOSE com ARG** — `EXPOSE ${APP_PORT}` + `ARG APP_PORT=8083` → porta `8083`
3. **Arquivo .env** — `APP_PORT=8083` → sobrescreve qualquer valor anterior

Além disso, se o projeto contiver um arquivo `.env`, todas as variáveis são automaticamente injetadas como `environment` no compose stack do Portainer, eliminando a necessidade de configuração manual.

### 5. Compatibilidade com Docker Socket Mount
Um desafio arquitetural significativo é que o Jenkins executa comandos Docker via socket mount (`/var/run/docker.sock`). Isso significa que o Docker CLI dentro do container Jenkins utiliza o **daemon do host**, que não resolve hostnames da rede interna do Docker Compose. A solução adotada:
- **Registry:** usa `localhost:5000` (porta mapeada) ao invés de `registry:5000` (hostname interno)
- **Portainer:** usa `https://portainer:9443` (acessível via rede compose, pois é chamado por `curl` dentro do container)

### 6. Gestão de Tokens com Recriação de Container
Um `docker restart` não recarrega variáveis de ambiente do `.env`. A stack resolve isso com `docker compose up -d jenkins`, que detecta a mudança no `.env` e **recria** o container, garantindo que o token SonarQube atualizado seja injetado via JCasC.

---

## Exemplificação Prática: O Fluxo de Análise e Deploy

### Estágio de Qualidade (SonarQube)
A integração garante que nenhum código chegue à produção sem passar pelos critérios de aceitação. O token de autenticação é passado explicitamente via `-Dsonar.token`, pois o plugin Maven do SonarQube 4.x não lê automaticamente a variável de ambiente injetada pelo `withSonarQubeEnv`:

```groovy
stage('SonarQube Analysis') {
    withSonarQubeEnv('SonarQube') {
        sh "mvn sonar:sonar -Dsonar.projectKey=${projectKey} -Dsonar.token=${env.SONAR_AUTH_TOKEN}"
    }
}
stage('Quality Gate') {
    timeout(time: 5, unit: 'MINUTES') {
        waitForQualityGate abortPipeline: true
    }
}
```

### Deploy Declarativo via API do Portainer
O deploy não é apenas o envio de uma imagem, mas a atualização de uma "Stack". O pipeline detecta automaticamente variáveis de ambiente no arquivo `.env` e as injeta no container de destino, além de ler a instrução `EXPOSE` do Dockerfile para mapear as portas corretamente.

```groovy
// Detecção automática de porta (suporta EXPOSE direto, ARG e .env)
def appPort = '8080'
def expose = sh(script: "grep -i '^EXPOSE' Dockerfile | grep -oE '[0-9]+' || true", returnStdout: true).trim()
if (!expose) {
    expose = sh(script: "grep -i '^ARG.*PORT' Dockerfile | grep -oE '[0-9]+' || true", returnStdout: true).trim()
}
if (fileExists('.env')) {
    def envPort = sh(script: "grep -i '^APP_PORT=' .env | cut -d= -f2 || true", returnStdout: true).trim()
    if (envPort) { appPort = envPort }
}
```

```bash
# Chamada à API para deploy/update de stack
curl -X POST 'https://portainer:9443/api/stacks/create/standalone/string?endpointId=1' \
     -H "Authorization: Bearer ${JWT_TOKEN}" \
     --insecure \
     -d "{ \"name\": \"${APP_NAME}\", \"stackFileContent\": \"${DOCKER_COMPOSE_YAML}\" }"
```

---

## Desafios Técnicos e Soluções

| Desafio | Causa Raiz | Solução |
|---------|-----------|--------|
| `env.LANG` retornava `null` | Conflito com variável de sistema Linux | Renomeado para `DETECTED_LANG` (variável Groovy local) |
| Token SonarQube não chegava ao Jenkins | `docker restart` não recarrega `.env` | Usar `docker compose up -d` que recria o container |
| `docker push` falhava com "no such host" | Docker daemon do host não resolve rede compose | Usar `localhost:5000` (porta mapeada) |
| Portainer rejeitava requests | Porta 9443 é HTTPS, não HTTP | Usar `https://` + `--insecure` |
| `EXPOSE ${APP_PORT}` não detectava porta | grep não encontrava número | Fallback para ARG default e .env |
| PowerShell 5.1 falhava com curl | `%` e `"` interpretados pelo PS | Usar `'%{http_code}'` e `'{\"key\":\"val\"}'` |
| SCM Polling disparava builds em loop | `cleanWs()` apagava `.git` | Excluir `.git` do cleanup |

---

## Conclusão

Esta solução transcende a simples automação; ela estabelece uma base de **Engenharia de Confiabilidade (SRE)**. Ao integrar análise estática profunda, gestão de artefatos privada e deploy automatizado, reduzimos o *Time-to-Market* e aumentamos a resiliência operacional.

A stack apresentada é um exemplo real de como a orquestração inteligente de ferramentas *Open Source* pode rivalizar com soluções pagas proprietárias, oferecendo total controle sobre o ciclo de vida do software.

---

## Referências e Leituras Recomendadas

1.  **HUMBLE, Jez; FARLEY, David.** *Continuous Delivery: Reliable Software Releases through Build, Test, and Deployment Automation*. Addison-Wesley Professional.
2.  **FORSGREN, Nicole; HUMBLE, Jez; KIM, Gene.** *Accelerate: The Science of Lean Software and DevOps*. IT Revolution Press (Referência para métricas DORA).
3.  **Jenkins.io.** *Jenkins Configuration as Code (JCasC) Documentation*. Disponível em: https://www.jenkins.io/projects/jcasc/
4.  **SonarQube Documentation.** *Clean Code and Security Analysis*. Disponível em: https://docs.sonarqube.org/
5.  **Docker Documentation.** *Best practices for writing Dockerfiles*. Disponível em: https://docs.docker.com/develop/develop-images/dockerfile_best-practices/
6.  **Portainer.io.** *API Documentation and Stack Management*. Disponível em: https://docs.portainer.io/api
