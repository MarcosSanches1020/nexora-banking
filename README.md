# NexoraBanking

Banco digital construído como **ecossistema de microsserviços** em Java, Spring Boot e Kafka.
Cada serviço tem o próprio banco de dados, e eles conversam por eventos.

> **Status:** modelagem de `customers` e `accounts` concluída. Implementação em andamento,
> guiada por TDD: o `customers` já cadastra e o esqueleto do `accounts` já roda. Este
> repositório é o **hub** do projeto: arquitetura, decisões e o ambiente local.

---

## Arquitetura

```mermaid
flowchart TB
    WEB["<b>NexoraBankingWeb</b><br/><i>internet banking</i>"]
    KC["<b>Keycloak</b><br/><i>identidade · roles · JWT</i>"]

    WEB -->|autentica| KC

    subgraph SVC [" "]
        direction LR
        CUS["<b>customers</b><br/><i>cadastro · KYC</i>"]
        ACC["<b>accounts</b><br/><i>conta · ledger · cheque especial</i>"]
        PAY["<b>payments</b><br/><i>transferência · PIX · SAGA</i>"]
    end

    WEB -->|REST + JWT| CUS
    WEB -->|REST + JWT| ACC
    WEB -->|REST + JWT| PAY

    CUS --- DBA[("Postgres")]
    ACC --- DBB[("Postgres")]
    PAY --- DBC[("Postgres")]

    KAFKA{{"<b>Kafka + Schema Registry</b><br/>eventos Avro · at-least-once"}}

    CUS <--> KAFKA
    ACC <--> KAFKA
    PAY <--> KAFKA
```

Nenhuma chave estrangeira cruza a fronteira entre serviços. O que atravessa é **evento**,
com os dados de que o consumidor precisa para decidir sozinho.

## Repositórios

| repositório | responsabilidade | status |
|---|---|---|
| **nexora-banking** | hub: arquitetura, decisões, `docker-compose` | 📐 você está aqui |
| [nexora-customers](https://github.com/MarcosSanches1020/nexora-customers) | cadastro do cliente, KYC automático | 🚧 em construção |
| [nexora-accounts](https://github.com/MarcosSanches1020/nexora-accounts) | conta, ledger em partida dobrada, cheque especial | 🚧 em construção |
| [nexora-payments](https://github.com/MarcosSanches1020/nexora-payments) | transferência interna, PIX, orquestração | 🔜 em breve |
| [NexoraBankingWeb](https://github.com/MarcosSanches1020/NexoraBankingWeb) | internet banking | 🔜 em breve |

---

## Decisões de engenharia em destaque

**Dinheiro não aceita aproximação.** Os valores são `BIGINT` em centavos e sempre andam
com a moeda. `float` e `double` são proibidos.

**Saldo não é campo, é consequência.** O saldo sai da soma de um ledger append-only em
**partida dobrada**: as linhas de toda transação somam zero. Uma query prova que nenhum
centavo nasceu ou sumiu no sistema inteiro:

```sql
SELECT transaction_id FROM ledger_entry
GROUP BY transaction_id HAVING SUM(amount_cents) <> 0;   -- 0 linhas = íntegro
```

**Invariantes garantidas pelo banco, não pela aplicação.** Triggers impedem `UPDATE` e
`DELETE` no ledger, exigem que a transação feche em zero no `COMMIT` e não deixam a conta
furar o limite. Estorno é lançamento novo, nunca edição.

**Outbox + Inbox.** Gravar no banco e publicar no Kafka são dois sistemas, sem transação
que abrace os dois. A outbox garante que o evento sai uma vez, e a tabela de mensagens
processadas garante que ele é processado uma vez. As duas pontas usam o mesmo UUID.

**Arquitetura hexagonal com domínio rico.** A regra de negócio não conhece Spring, banco
nem Kafka. É isso que permite TDD de verdade: o teste de domínio roda em milissegundos,
sem container.

**Testcontainers, nunca H2.** O teste que toca banco roda em Postgres real. O H2 não tem
`JSONB`, `INET` nem índice parcial, então passaria verde com a produção quebrada.

**CPF com blind index.** O CPF é cifrado com AES-GCM para leitura e indexado por
HMAC-SHA256 com pepper para busca. Hash sem segredo cai por força bruta, porque o CPF tem
só 11 dígitos.

---

## Stack

Java 25 · Spring Boot 4.2 · Apache Kafka · Schema Registry (Avro) · PostgreSQL 18 ·
Flyway · Keycloak · Testcontainers · JUnit 5 · Docker Compose

## Roadmap

- [x] Modelagem de `customers` (6 tabelas) e `accounts` (7 tabelas)
- [x] Esqueleto do `customers`: Spring Boot + Postgres + Flyway, testado com Testcontainers
- [ ] `customers`: cadastro, KYC assíncrono, outbox
- [x] Esqueleto do `accounts`: Spring Boot + Postgres próprio + Flyway, testado com Testcontainers
- [ ] `accounts`: abertura de conta por evento, ledger, extrato
- [ ] `payments`: transferência interna e PIX com SAGA
- [ ] `NexoraBankingWeb`: login, extrato e transferência
- [ ] **Fase 2: Open Finance**, com consentimento (criar, autorizar, revogar, expirar)
      expondo os dados do banco para terceiros

## Como este projeto é construído

O NexoraBanking é desenvolvido por uma pessoa com um **time de agentes de IA**
(Claude Code), cada um com um papel: um agilista dono do board, um dev backend, um QA
e um tech lead que despacha e revisa. O desenvolvedor humano decide escopo, aprova e é o
único que sobe ambiente.

- **Cada tarefa é um card** com contexto e *Definition of Done* verificável.
- **Quem implementa não aprova.** O QA valida por conta própria, com sondas de controle
  (provar que o teste falha quando o sistema quebra), e pode segurar o card.
- **Card só fecha com a validação humana**, registrada no card com a evidência.
- **Decisões ficam escritas** com o motivo e a alternativa descartada, porque a IA não
  lembra da conversa de ontem.

## Rodando localmente

### Tudo com um comando: `ambiente-local.ps1`

Sobe o ecossistema inteiro no Windows (PowerShell 5.1 ou 7). Assume os repositórios como
pastas irmãs: `nexora-banking`, `nexora-customers`, `nexora-accounts` e `NexoraBankingWeb`.

```powershell
.\ambiente-local.ps1          # compose (bancos + Keycloak), uma janela por API e o front na janela atual
.\ambiente-local.ps1 -Parar   # docker compose down; as janelas das APIs e do front fecham na mão
```

| passo | o que faz | espera por |
|---|---|---|
| 1 | confere se o Docker está de pé | `docker info` |
| 2 | `docker compose up -d --wait` | healthcheck de `customers-db`, `accounts-db` e `keycloak` |
| 3 | `mvnw spring-boot:run` de cada API, numa janela com título, com o JDK 25 | a porta da API abrir (8101, 8102) |
| 4 | `npm run dev` do front | Vite na 8100 |

O script lê o `.env.local` deste repositório só dentro do próprio processo: as janelas das APIs
herdam as variáveis, nada é gravado em arquivo e nenhum valor é impresso. Se faltar uma variável
que uma API exige, ele para dizendo o nome. Essas variáveis saem da sessão antes do front subir
(o Vite não precisa delas) e em qualquer saída do script, inclusive falha e Ctrl+C. Ao sair, você
volta para a pasta onde estava. Se a porta de uma API ou a 8100 do front já estiver ocupada (por
exemplo, a API rodando no IntelliJ), ele para em vez de confundir a instância antiga com a nova.

**JDK.** As APIs exigem JDK 25 (o `maven-enforcer` recusa versão mais antiga). Não precisa mexer
no `JAVA_HOME`. O script usa o `JAVA_HOME` atual se ele já for 25. Se não for, procura um JDK 25
pelo arquivo `release` em `%USERPROFILE%\.jdks` (onde o IntelliJ baixa) e em `Program Files\Java`,
`Eclipse Adoptium`, `Microsoft` e `Amazon Corretto`. O passo 3 mostra qual JDK foi usado. Esse
`JAVA_HOME` vale só para as janelas das APIs: a sessão volta ao `JAVA_HOME` de antes, e o do
sistema não muda. Se não achar nenhum JDK 25, o script para dizendo onde procurou.

**Serviço novo** (ex.: `payments`) é uma linha na lista `$SERVICOS` no topo do script. O banco dele
entra no `docker-compose.yml`, que o script já sobe inteiro.

### Passo a passo, na mão

Hoje o compose sobe o Postgres do `customers`, o Postgres do `accounts` e o Keycloak. Cada
serviço tem container, volume e banco próprios. Os outros serviços entram conforme nascem.

```bash
cp .env.example .env.local        # preencha usuário e senha
docker compose --env-file .env.local up -d
docker compose --env-file .env.local ps   # customers-db na 5501 e accounts-db na 5502, ambos healthy
docker compose --env-file .env.local exec customers-db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
docker compose --env-file .env.local exec accounts-db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
docker compose --env-file .env.local down # para os containers; o volume com os dados fica
```

**Todo** comando `docker compose` leva `--env-file .env.local`, inclusive `ps`, `exec` e
`down`: o compose exige as credenciais do `.env.local` (Postgres e admin do Keycloak) em
qualquer comando, não só no `up`, e sozinho ele só lê um arquivo chamado `.env`, nunca o
`.env.local`. Se faltar alguma, o comando para dizendo qual.

### Keycloak: criar conta e entrar

O Keycloak sobe em modo `start-dev` na porta **8180**, importa o realm `nexora` de
[`keycloak/realm/nexora-realm.json`](keycloak/realm/nexora-realm.json) no boot e usa o tema
de login `nexora`, de [`keycloak/themes/nexora`](keycloak/themes/nexora). Nada é configurado à
mão no console.

| passo | o que fazer | o que deve acontecer |
|---|---|---|
| 1 | garantir `KEYCLOAK_ADMIN_USERNAME` e `KEYCLOAK_ADMIN_PASSWORD` no `.env.local` (nomes no `.env.example`) | sem elas, o `up` falha com `defina KEYCLOAK_ADMIN_... no .env.local` |
| 2 | `docker compose --env-file .env.local up -d` | sobem `customers-db`, `accounts-db` e `keycloak` |
| 3 | `docker compose --env-file .env.local ps` | `keycloak` em `healthy` (leva cerca de 1 minuto no primeiro boot) |
| 4 | abrir [http://localhost:8180/realms/nexora/account](http://localhost:8180/realms/nexora/account) | tela **Entrar na sua conta** em português, fundo escuro, logotipo N e "NexoraBanking", botão **Entrar** em ciano e o link **Criar conta** |
| 5 | clicar em **Criar conta** | formulário só com **E-mail**, senha e confirmação (sem username, sem nome) e a lista **Sua senha precisa ter:** abaixo da senha |
| 6 | digitar a senha aos poucos | cada item da lista troca de `○` para `✓` (e de cor) assim que é atendido |
| 7 | tentar `Nexo#12` (curta), `nexora#2026` (sem maiúscula), `NEXORA#2026` (sem minúscula), `Nexora#Bank` (sem número), `Nexora2026` (sem especial) e a senha igual ao email | cada uma recusada pelo servidor com mensagem da política, mesmo ignorando a lista |
| 8 | cadastrar com email e uma senha que marca os 6 itens (ex.: `Nexora#2026`) | entra direto na conta, sem pedir confirmação de email |
| 9 | sair (menu do usuário, **Sair**) e entrar de novo com o mesmo email e senha | login aceito |

Para o caso "senha igual ao email", o email precisa cumprir o resto da política: use algo
como `Teste.1@nexora.dev` e a mesma string como senha.

O console de administração fica em [http://localhost:8180/admin](http://localhost:8180/admin),
com o admin do `.env.local`.

**Recriar do zero.** O Keycloak usa o banco H2 interno do modo dev, sem volume: o realm volta
do arquivo, os usuários de teste somem.

```bash
docker compose --env-file .env.local up -d --force-recreate keycloak
```

Se o realm já existe no banco, o import é pulado. Por isso, depois de editar o
`nexora-realm.json` (política de senha, idioma, tema do realm), é preciso recriar o container
(comando acima) para a mudança valer.

### Tema de login `nexora`

Herda o `keycloak.v2` (o tema padrão de login do Keycloak 26) e troca só CSS, imagens,
mensagens e um script, sem sobrescrever nenhum template `.ftl`:

| arquivo | o que faz |
|---|---|
| `login/theme.properties` | herda `keycloak.v2`, carrega o CSS e o script, fixa o modo escuro |
| `login/resources/css/tokens.css` | cópia do `tokens.css` do NexoraBankingWeb: mude lá e copie aqui |
| `login/resources/css/nexora.css` | aplica os tokens nos componentes do PatternFly 5 que o Keycloak usa |
| `login/resources/img/` | logotipo e fundo, os mesmos da home |
| `login/messages/messages_pt_BR.properties` | só os textos do Keycloak que ficam estranhos com email como login |
| `login/resources/js/password-rules.js` | as regras da política de senha, num lugar só |
| `login/resources/js/password-checklist.js` | monta a lista ao vivo no cadastro |

Em `start-dev` o cache de tema fica desligado: CSS, JS e mensagens editados aparecem com F5,
sem recriar o container. Mudou a pasta montada ou o realm? Aí recria.

A lista no cadastro **espelha** a política do realm; quem recusa a senha é o servidor. Se a
política mudar no `nexora-realm.json`, mude junto as constantes de `password-rules.js`. As
regras têm teste, sem dependência nenhuma (Node 22+):

```bash
node --test keycloak/test/*.test.mjs
```

Contraste dos pares usados no tema (WCAG 2.x, mesmos tokens do guia de identidade):

| frente / fundo | onde aparece | razão | mínimo |
|---|---|---|---|
| `text` / `surface-raised` | nome, título, texto do card | 15.33 | 4.5 |
| `text-muted` / `surface-raised` | rótulos, rodapé do card | 8.55 | 4.5 |
| `primary` / `surface-raised` | link | 6.17 | 4.5 |
| `danger` / `surface-raised` | erro abaixo do campo | 6.75 | 4.5 |
| `danger` / `surface-muted` | alerta de erro | 7.94 | 4.5 |
| `text-muted` / `surface-muted` | lista de senha (pendente), botão desabilitado | 10.07 | 4.5 |
| `success` / `surface-muted` | lista de senha (atendido) | 11.35 | 4.5 |
| `on-primary` / `primary` | rótulo do botão primário | 7.26 | 4.5 |
| `on-primary` / `primary-hover` | rótulo do botão em hover | 10.05 | 4.5 |
| `primary` / `surface-raised` | botão primário contra o card | 6.17 | 3 |
| `border-control` / `surface-raised` | borda do campo contra o card | 3.29 | 3 |
| `focus` / `surface-raised` | anel de foco | 9.87 | 3 |

O fundo com a imagem fica fora do card: todo texto cai em `surface-raised` ou `surface-muted`,
cores lisas, então as razões acima valem em qualquer largura de tela.

O serviço em si roda a partir do [nexora-customers](https://github.com/MarcosSanches1020/nexora-customers)
(Java 25). Ele não lê o `.env.local` sozinho: as mesmas variáveis precisam estar carregadas
no ambiente do processo (run config do IntelliJ apontando para o `.env.local` como env file,
ou o shell). Se faltar alguma, ou estiver vazia, a aplicação para no boot dizendo qual.

Com o `customers` rodando, a API dele fica documentada no Swagger UI:
[http://localhost:8101/swagger-ui.html](http://localhost:8101/swagger-ui.html)
(o contrato OpenAPI em JSON: `http://localhost:8101/v3/api-docs`).

O `accounts` roda a partir do [nexora-accounts](https://github.com/MarcosSanches1020/nexora-accounts)
da mesma forma, com as variáveis `ACCOUNTS_DB_*` do mesmo `.env.local`, na porta **8102**:
Swagger UI em [http://localhost:8102/swagger-ui.html](http://localhost:8102/swagger-ui.html).
