# NexoraBanking

Banco digital construído como **ecossistema de microsserviços** em Java, Spring Boot e Kafka.
Cada serviço tem o próprio banco de dados, e eles conversam por eventos.

> **Status:** modelagem de `customers` e `accounts` concluída. Implementação em andamento,
> guiada por TDD: o esqueleto do `customers` já roda. Este repositório é o **hub** do
> projeto: arquitetura, decisões e o ambiente local.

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
| [nexora-accounts](https://github.com/MarcosSanches1020/nexora-accounts) | conta, ledger em partida dobrada, cheque especial | 🔜 em breve |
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

Hoje o compose sobe o Postgres do `customers` e o Keycloak. Os outros serviços entram
conforme nascem.

```bash
cp .env.example .env.local        # preencha usuário e senha
docker compose --env-file .env.local up -d
docker compose --env-file .env.local ps   # customers-db (healthy) na porta 5501
docker compose --env-file .env.local exec customers-db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
docker compose --env-file .env.local down # para os containers; o volume com os dados fica
```

**Todo** comando `docker compose` leva `--env-file .env.local`, inclusive `ps`, `exec` e
`down`: o compose exige as credenciais do `.env.local` (Postgres e admin do Keycloak) em
qualquer comando, não só no `up`, e sozinho ele só lê um arquivo chamado `.env`, nunca o
`.env.local`. Se faltar alguma, o comando para dizendo qual.

### Keycloak: criar conta e entrar

O Keycloak sobe em modo `start-dev` na porta **8180** e importa o realm `nexora` de
[`keycloak/nexora-realm.json`](keycloak/nexora-realm.json) no boot. Nada é configurado à mão
no console.

| passo | o que fazer | o que deve acontecer |
|---|---|---|
| 1 | garantir `KEYCLOAK_ADMIN_USERNAME` e `KEYCLOAK_ADMIN_PASSWORD` no `.env.local` (nomes no `.env.example`) | sem elas, o `up` falha com `defina KEYCLOAK_ADMIN_... no .env.local` |
| 2 | `docker compose --env-file .env.local up -d` | sobem `customers-db` e `keycloak` |
| 3 | `docker compose --env-file .env.local ps` | `keycloak` em `healthy` (leva cerca de 1 minuto no primeiro boot) |
| 4 | abrir [http://localhost:8180/realms/nexora/account](http://localhost:8180/realms/nexora/account) | tela de login do realm `nexora`, com o link **Register** |
| 5 | clicar em **Register** | formulário só com **email**, senha e confirmação (sem username, sem nome) |
| 6 | tentar as senhas `abc1234` (curta), `abcdefgh` (sem dígito) e a própria senha igual ao email | cada uma recusada com mensagem da política |
| 7 | cadastrar com email e uma senha válida (8+ caracteres, ao menos 1 dígito, diferente do email) | entra direto na conta, sem pedir confirmação de email |
| 8 | sair (menu do usuário, **Sign out**) e entrar de novo com o mesmo email e senha | login aceito |

Para o caso "senha igual ao email", o email precisa cumprir o resto da política: use algo
como `teste1@nexora.dev` e a mesma string como senha.

O console de administração fica em [http://localhost:8180/admin](http://localhost:8180/admin),
com o admin do `.env.local`.

**Recriar do zero.** O Keycloak usa o banco H2 interno do modo dev, sem volume: o realm volta
do arquivo, os usuários de teste somem.

```bash
docker compose --env-file .env.local up -d --force-recreate keycloak
```

Se o realm já existe no banco, o import é pulado. Por isso, depois de editar o
`nexora-realm.json`, é preciso recriar o container (comando acima) para a mudança valer.

O serviço em si roda a partir do [nexora-customers](https://github.com/MarcosSanches1020/nexora-customers)
(Java 25). Ele não lê o `.env.local` sozinho: as mesmas variáveis precisam estar carregadas
no ambiente do processo (run config do IntelliJ apontando para o `.env.local` como env file,
ou o shell). Se faltar alguma, ou estiver vazia, a aplicação para no boot dizendo qual.

Com o `customers` rodando, a API dele fica documentada no Swagger UI:
[http://localhost:8101/swagger-ui.html](http://localhost:8101/swagger-ui.html)
(o contrato OpenAPI em JSON: `http://localhost:8101/v3/api-docs`).
