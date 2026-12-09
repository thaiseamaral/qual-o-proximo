# Roadmap detalhado

O README traz o roadmap resumido. Aqui cada item tem o mesmo formato: **o que é**, **por que importa**, **como vamos fazer**, **depende de** e **decisões em aberto**.

Legenda: ✅ pronto · ⬜ pendente

---

## 1. Fundação ✅

| Item | O que é |
| --- | --- |
| Repositório | GitHub com branch por funcionalidade, PR e ruleset na `main` (exige PR e CI verde, bloqueia force push) |
| Ambiente | Python 3.13 em `.venv`, dbt Core 1.12, BigQuery sandbox, login por `gcloud auth application-default login` |
| CI | GitHub Actions a cada PR: `ruff check` (padrão do código) e `pytest` (28 testes do Python). O que cada teste confere: [testes.md](testes.md) |
| SDD | Spec escrita antes do código, com critérios de aceite: [spec-fase-1.md](spec-fase-1.md) |

## 2. Catálogo ✅

Duas fontes, três camadas e 17 regras de negócio. Detalhe em [arquitetura.md](arquitetura.md) e [regras-de-negocio.md](regras-de-negocio.md).

| Item | O que é |
| --- | --- |
| UCSD | Arquivos do Goodreads (2017), recortes Children e Young Adult: 214 mil edições |
| Open Library | API pública para livros depois de 2017. Script com retry, pausa de 1 s e carga append |
| Bronze → silver → gold | JSON cru → views tipadas por fonte → `dim_obra` com as regras de negócio |

## 3. Entrega (MCP) ✅

| Item | O que é |
| --- | --- |
| Servidor MCP | Python com o SDK oficial. O Claude escolhe a ferramenta; o servidor roda SQL fixo e parametrizado, só na gold |
| `buscar_obra` | Busca por termo no título ou na sinopse |
| `livros_do_autor` | Busca pelo nome do autor |

---

## 4. Orquestração ⬜

### 4.1 Airflow local

- **O que é:** um orquestrador roda as etapas do pipeline **sozinho, na ordem certa**, e para se algo falhar. O Apache Airflow é open source e é o padrão de mercado.
- **Por que:** hoje cada etapa é manual: alguém roda a ingestão e o `dbt build`. Se ninguém rodar, a gold fica desatualizada e o Claude não vê os livros novos.
- **Como:**
  1. Airflow rodando no computador com Docker.
  2. Uma **DAG** (o fluxo de tarefas, em Python): ingestão (scripts Python → bronze) → `dbt build` (silver, gold e testes). Se um teste falhar, a gold não é atualizada.
  3. Integração dbt + Airflow com o pacote `astronomer-cosmos`: cada modelo do dbt vira uma tarefa no Airflow, com o seu teste logo depois.
  4. Dois gatilhos: **agendado** (ex.: toda semana, rebuscar as autoras conhecidas, que é o TTL) e **sob demanda** (o livro não está na gold: dispara a busca na API e o `dbt build`, que é o cache-aside).
- **Custo:** o Airflow é gratuito, e rodando local com Docker não há custo. O Cloud Composer (Airflow gerenciado do Google) é pago e fica para produção. Limitação: só roda com o computador ligado.
- **Depende de:** separar dev e prod (7.2), porque um robô não pode gravar na mesma gold em que se testa; Docker instalado.
- **Decisões em aberto:** frequência do agendamento; Astro CLI ou o docker-compose oficial do Airflow; como o MCP dispara a busca sob demanda.

---

## 5. Histórico do leitor ⬜

O sistema precisa saber **o que o leitor já leu** para recomendar algo pessoal. Os três itens abaixo fazem isso, cada um de um jeito.

### 5.1 Foto da estante

- **O que é:** o leitor tira uma foto da estante e o app lê os títulos.
- **Por que:** digitar 30 títulos ninguém faz; uma foto leva 5 segundos. É também um tipo novo de ingestão: dado não estruturado (imagem) virando dado estruturado (título e autor).
- **Como:**
  1. Um modelo de visão (IA que entende imagem) recebe a foto e devolve JSON com título e autor de cada lombada.
  2. O JSON é validado com Pydantic e gravado cru na bronze (`raw_foto_estante`). A imagem não é versionada.
  3. Cada título é procurado na gold. Se não estiver, o script da Open Library busca (cache-aside, item 4.4).
  4. Cada livro da foto vira um evento "tenho este livro" no histórico do leitor.
- **Depende de:** catálogo ✅, histórico de eventos (5.2), cache-aside (5.4).
- **Decisões em aberto:** qual API de visão usar e quanto custa por foto; o que fazer quando a leitura da lombada vier errada.

### 5.2 `registrar_leitura`

- **O que é:** ferramenta do MCP para o leitor contar o que leu: "li Caraval, dei nota 5" ou "abandonei".
- **Por que:** a foto diz que o leitor **tem** o livro, não se leu nem se gostou. A nota é o sinal mais forte para a recomendação.
- **Como:** a ferramenta grava um evento na bronze (`raw_eventos_leitor`, append por load job, porque o sandbox não tem `INSERT`). A gold ganha `dim_leitor` (leitores com ids anônimos) e `fct_interacao` (um evento por linha: lido, avaliado, abandonado, recomendado, aceito, recusado).
- **Depende de:** nada; pode começar a qualquer momento.
- **Decisões em aberto:** quais tipos de evento aceitar; como identificar o leitor sem dado pessoal.

### 5.3 Kindle

- **O que é:** importar o histórico de leitura do Kindle.
- **Por que:** é o único sinal de **comportamento**: se o leitor terminou ou abandonou no meio, quando leu, quanto tempo levou, que trechos destacou. Abandonar no capítulo 3 diz "não gostei" melhor que qualquer nota.
- **Como:** a Amazon permite baixar os próprios dados (pedido de dados pessoais). O arquivo vai cru para a bronze e vira eventos na `fct_interacao`.
- **Depende de:** histórico de eventos (5.2).
- **Decisões em aberto:** formato do arquivo da Amazon; quais sinais usar.

### 5.4 Cache-aside e TTL

- **O que é:** antes de chamar a API, olhar se a obra já está na gold. **TTL** é o prazo depois do qual vale buscar de novo.
- **Por que:** evita chamadas repetidas, é mais rápido e continua funcionando se a API cair. Rebuscar depois do prazo traz livros novos da autora.
- **Como:** a aplicação consulta a gold; só se não achar (ou se a última carga for mais antiga que o TTL) roda o `buscar_openlibrary` e o `dbt build`.
- **Depende de:** aplicação (item 8).
- **Decisões em aberto:** o valor do TTL (ex.: 30 dias).

---

## 6. Recomendação ⬜

Hoje quem escolhe o próximo livro é o Claude, sobre os dados da gold. Este bloco cria o **modelo de recomendação próprio**: o modelo escolhe e o Claude só explica.

### 6.1 Interações do UCSD

- **O que é:** carregar quem leu o quê, com nota (10 milhões de interações no recorte Children; o Young Adult também tem o seu arquivo).
- **Por que:** sem histórico de muitos leitores não há como medir se a recomendação acerta (6.5).
- **Como:** o mesmo caminho dos livros: `carregar_ucsd` → bronze → `stg_ucsd__interactions` → `fct_interacao`.
- **Decisões em aberto:** carregar tudo ou uma amostra (limite de 10 GiB do sandbox).

### 6.2 Embeddings das sinopses

- **O que é:** transformar cada sinopse numa lista de números que guarda o **significado** (representação vetorial). Sinopses parecidas viram números parecidos, mesmo sem as mesmas palavras.
- **Por que:** é o que permite achar "livros como Caraval" entre 99 mil obras, e resolve o problema da busca por palavra ("dragonfly" achado por "dragon").
- **Como:** um script em lote chama um modelo de embedding e grava a coluna `vec_sinopse` (lista de números) para cada obra apta.
- **Decisões em aberto:** qual modelo. `ML.GENERATE_EMBEDDING` do BigQuery exige faturamento; a alternativa gratuita é `sentence-transformers` em Python.

### 6.3 `recomendar`

- **O que é:** ferramenta do MCP que devolve o top N de próximos livros para um leitor, com o motivo.
- **Como:**
  1. Perfil do leitor = média dos embeddings das obras lidas, ponderada pela nota.
  2. Similaridade de cosseno entre o perfil e cada obra apta, em SQL no BigQuery.
  3. Filtros: tira o que já leu, abandonou ou recusou; o próximo volume da série tem prioridade.
  4. Motivo: um LLM recebe as obras lidas mais parecidas e escreve o porquê.
- **Depende de:** histórico (5.2) e embeddings (6.2).

### 6.4 Busca por gênero e nota

- **O que é:** ferramenta do MCP para pedidos como "romantasias com nota excelente".
- **Por que:** as colunas já existem na gold (`ds_generos`, `fl_romantasia`, `ds_faixa_nota`); falta o Claude conseguir pedir por elas.
- **Como:** uma ferramenta com parâmetros fixos (gênero, romantasia, faixa de nota) e SQL parametrizado na gold, igual às atuais.
- **Depende de:** nada; é o próximo item mais rápido.

### 6.5 Avaliação offline

- **O que é:** medir com números se a recomendação acerta.
- **Como:** esconder as últimas leituras de cada leitor, recomendar com o que veio antes e medir:
  - **precision@k:** das k recomendadas, quantas o leitor de fato leu depois;
  - **cobertura:** quantas obras diferentes aparecem nas recomendações (só recomendar os 50 famosos dá cobertura baixa).
- **Regra importante:** os dados do perfil são **point-in-time**: só usam eventos anteriores à data da recomendação, para não vazar o futuro.
- **Depende de:** interações (6.1) e `recomendar` (6.3).

---

## 7. Qualidade ⬜

### 7.1 dbt no CI

- **O que é:** o GitHub Actions rodar `dbt build` a cada PR, além de ruff e pytest.
- **Por que:** hoje o SQL do dbt só é testado quando alguém roda no próprio computador. Com o dbt no CI, um PR que quebra a gold não entra.
- **Como:** uma service account do Google Cloud guardada como secret no GitHub, um target `ci` no dbt que grava em datasets de teste e um passo novo no `ci.yml`.
- **Depende de:** separar dev e prod (7.2).

### 7.2 Separar dev e prod

- **O que é:** ambientes diferentes. Dev: datasets de quem está desenvolvendo. Prod: os datasets que o MCP lê, atualizados só depois do merge.
- **Por que:** hoje um `dbt build` local grava direto na gold que o MCP usa. Um teste mal feito chega ao consumidor.
- **Como:** targets `dev`, `ci` e `prod` no `profiles.yml` e a macro `generate_schema_name` usando o target no nome do dataset.

### 7.3 Contratos na gold

- **O que é:** `contract: enforced` na `dim_obra`, declarando o nome e o tipo de cada coluna.
- **Por que:** se alguém renomear ou mudar o tipo de uma coluna, o dbt falha **antes** de criar a tabela, e o MCP nunca quebra em produção. Os testes conferem o **conteúdo**; o contrato confere a **estrutura**.
- **Como:** declarar `data_type` das colunas da `dim_obra` no `_gold__models.yml`.

### 7.4 Desempenho

- **O que é:** a `dim_obra` leva cerca de 5 minutos.
- **Por que:** a view de estantes abre o JSON de 200 mil livros a cada execução (view não guarda resultado).
- **Como:** materializar `stg_ucsd__book_shelves` como tabela.

### 7.5 Regras a revisar

Herdar gênero e faixa etária da série, casamento por título + autor e o corte de 50 avaliações. Detalhe nos pendentes de [regras-de-negocio.md](regras-de-negocio.md).

---

## 8. Demonstração ⬜

### 8.1 Aplicação web

- **O que é:** uma página onde o leitor informa o que leu (foto, Kindle ou título) e recebe o próximo livro com capa e motivo.
- **Por que:** mostrar o uso na prática, sem precisar do Claude Desktop.
- **Como:** uma página que consulta a gold por uma conta de serviço só de leitura e usa a ferramenta `recomendar`.
- **Depende de:** recomendação (6.3) e cache-aside (5.4).
- **Decisões em aberto:** onde hospedar; como não redistribuir os dados do UCSD (licença acadêmica).
