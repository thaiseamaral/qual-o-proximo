# Qual o Próximo?

Plataforma de recomendação de livros construída de ponta a ponta: ingestão em Python, camadas bronze, silver e gold no BigQuery com dbt, e entrega para um agente de IA via MCP.

O projeto nasceu de uma necessidade real: ajudar uma leitora jovem a escolher o próximo livro a partir do que ela já leu. O foco é a **camada de dados**: regras de negócio decididas com dados, testes, CI e um servidor MCP que lê só da gold.

## Arquitetura

```mermaid
flowchart LR
    A[📦 Goodreads UCSD<br/>arquivo] --> C[🐍 Ingestão<br/>Python]
    B[🌐 Open Library<br/>API] --> C
    C --> D[(🥉 Bronze<br/>JSON cru)]
    D --> E[🥈 Silver<br/>views limpas e tipadas]
    E --> F[🥇 Gold<br/>dim_obra<br/>regras de negócio]
    F --> G[🔌 Servidor MCP<br/>lê só da gold]
    G --> H[🤖 Claude]
    O[⏱️ Airflow<br/>orquestração<br/>pendente] -. agenda .-> C
    O -. dbt build .-> F
```

- **Bronze:** o dado como veio da fonte (JSON cru), gravado pelos scripts Python. Nada é interpretado.
- **Silver:** uma view limpa e tipada por fonte. Limpa e documenta, não decide.
- **Gold:** `dim_obra`, uma linha por obra juntando as duas fontes, com as regras de negócio. **É a única camada que o MCP lê.**

## Visão geral

| Fase | Bloco | Itens principais | Regra ou descrição |
| --- | --- | --- | --- |
| **1** ✅ | Fundação | Repositório · spec · CI · testes | PR obrigatório com CI verde; 28 testes Python e 37 do dbt |
| **1** ✅ | Catálogo | UCSD · Open Library · bronze → silver → gold | 113,7 mil obras, uma linha por obra, 17 regras de negócio validadas com dados |
| **1** ✅ | Entrega | Servidor MCP · `buscar_obra` · `livros_do_autor` | O Claude escolhe a ferramenta; o servidor roda SQL fixo e parametrizado, só na gold |
| **1** ⬜ | Orquestração | Airflow local · DAG ingestão → `dbt build` | O pipeline roda sozinho, na ordem, com os testes; hoje é manual |
| **2** ⬜ | Histórico do leitor | Foto da estante · `registrar_leitura` · Kindle · cache-aside | O sistema passa a saber o que o leitor leu |
| **2** ⬜ | Recomendação | Embeddings · `recomendar` · busca por gênero e nota · avaliação offline | Hoje quem escolhe o livro é o Claude; aqui entra o modelo próprio |
| **2** ⬜ | Qualidade | dbt no CI · dev e prod · contratos · desempenho | SQL quebrado não chega à gold que o MCP lê |
| **2** ⬜ | Aplicação web | Página de recomendação | O leitor informa o que leu e recebe o próximo livro com capa e motivo |

## Fase 1: base de dados

<details>
<summary><b>Fundação</b>: repositório, spec e CI com testes</summary>

- **Repositório:** branch por funcionalidade, PR obrigatório e ruleset na `main` (exige CI verde, bloqueia force push).
- **Spec (SDD):** requisitos e critérios de aceite escritos antes do código ([docs/spec-fase-1.md](docs/spec-fase-1.md)).
- **CI no GitHub Actions**, a cada PR:
  - `ruff`: confere o padrão do código sem rodar (import sem uso, variável esquecida, jeito antigo de escrever).
  - `pytest`: 28 testes, sem chamar internet nem BigQuery (respostas simuladas com `monkeypatch`):
    - **Download:** não baixa de novo o que já existe (`pula_quando_arquivo_ja_existe`) · não deixa arquivo pela metade (`falha_nao_deixa_arquivo_incompleto`)
    - **Carga:** respeita o limite (`ler_linhas_respeita_o_limite`) · pula linha vazia (`ler_linhas_pula_linhas_vazias`) · guarda o JSON cru com o controle da carga (`montar_registros_guarda_o_json_inteiro...`)
    - **API:** tenta de novo quando falha (`buscar_json_tenta_de_novo_e_depois_funciona`) · uma obra com erro não derruba as outras (`obra_com_erro_nao_derruba_as_outras`) · se identifica (`buscar_json_se_identifica_com_user_agent`)
    - **MCP:** nunca passa de 20 livros (`limitar_mantem_entre_1_e_o_maximo`) · expõe só as ferramentas previstas (`servidor_expoe_as_duas_ferramentas`)
- **Testes do dbt** (37, a cada `dbt build`): uma linha por obra (`unique`) · campos obrigatórios (`not_null`) · todo autor existe (`relationships`) · só valores permitidos na faixa de nota (`accepted_values`) · achados da fonte como aviso (`warn`).

Todos os testes, um por um: [docs/testes.md](docs/testes.md)
</details>

<details>
<summary><b>Catálogo</b>: duas fontes, três camadas, 17 regras de negócio</summary>

- **UCSD:** arquivos do Goodreads (2017), recortes Children e Young Adult: 214 mil edições.
- **Open Library:** API pública para os livros depois de 2017, com sinopse. Script com retry, pausa de 1 s e carga append na bronze.
- **Bronze → silver → gold:** JSON cru → views limpas e tipadas por fonte → `dim_obra`.
- **Principais regras da gold:**
  - **Grão por obra:** no Goodreads cada edição é um livro; 214.812 edições viram 113.642 obras.
  - **Nota:** média ponderada pelas avaliações das edições; confiável com 50 avaliações ou mais, e só no UCSD.
  - **Gêneros:** de-para de estantes (UCSD) e de assuntos (Open Library) para 14 gêneros em português.
  - **Romantasia:** obra com Fantasia e Romance.
  - **Duas fontes:** obra da Open Library com ISBN em comum com o UCSD é a mesma obra; o UCSD vence.
  - **Apto a recomendar:** tem título e sinopse e não é box set.

Todas as regras, com evidência e data: [docs/regras-de-negocio.md](docs/regras-de-negocio.md)
</details>

<details>
<summary><b>Entrega</b>: servidor MCP lendo só da gold</summary>

- O Claude escolhe a ferramenta e preenche os parâmetros; o servidor roda SQL fixo e parametrizado na gold. O texto do usuário entra como parâmetro, nunca colado no SQL.
- **`buscar_obra`:** busca por termo no título ou na sinopse.
- **`livros_do_autor`:** busca pelo nome do autor.
- As duas devolvem só obras aptas, as de nota confiável primeiro, com gêneros, romantasia, série, faixa de nota e capa.
- **Exemplo:** a pergunta "livros da Stephanie Garber" devolve Caraval uma vez só (uma linha por obra) e os livros de 2021 em diante vindos da Open Library, com série e romantasia.
</details>

<details>
<summary><b>Orquestração</b> (pendente): o pipeline roda sozinho</summary>

- **Hoje:** cada etapa é manual. Se ninguém rodar a ingestão e o `dbt build`, a gold fica desatualizada e o Claude não vê os livros novos.
- **Airflow** (open source) rodando local com Docker, sem custo. Uma DAG em Python: ingestão → bronze → `dbt build` (silver, gold e testes). Se um teste falhar, a gold não é atualizada.
- **dbt + Airflow** com o pacote `astronomer-cosmos`: cada modelo do dbt vira uma tarefa no Airflow.
- **Dois gatilhos:** agendado (rebuscar as autoras conhecidas toda semana) e sob demanda (livro que não está na gold).
- **Depende de** separar dev e prod. O Cloud Composer (Airflow gerenciado, pago) fica para produção.
</details>

## Fase 2: próximos passos

**Estado atual da recomendação:** hoje a escolha do próximo livro é feita pelo **Claude**, raciocinando sobre os livros que as ferramentas devolvem da gold. O projeto ainda não tem um modelo de recomendação próprio. Na fase 2, o modelo escolhe (embeddings + similaridade, medido com precision@k) e o Claude passa a só explicar a recomendação.

<details>
<summary><b>Histórico do leitor</b>: o sistema passa a saber o que o leitor leu</summary>

- **Foto da estante:** um modelo de visão lê os títulos; o que não está na gold é buscado na Open Library.
- **`registrar_leitura`:** "li, dei nota 5" ou "abandonei" vira evento na `fct_interacao`.
- **Kindle:** importar se terminou ou abandonou, quando leu e os trechos destacados.
- **Cache-aside e TTL:** olhar a gold antes de chamar a API; rebuscar só depois de um prazo (ex.: 30 dias).
</details>

<details>
<summary><b>Recomendação</b>: o modelo próprio substitui a escolha do Claude</summary>

- **Interações do UCSD:** quem leu o quê, com nota; base para medir se a recomendação acerta.
- **Embeddings:** a sinopse transformada em números que guardam o significado; sinopses parecidas, números parecidos.
- **`recomendar`:** perfil do leitor (média dos embeddings do que leu) × obras aptas, por similaridade de cosseno em SQL; o Claude só explica.
- **Busca por gênero e nota:** "romantasias excelentes", com colunas que já existem na gold.
- **Avaliação offline:** precision@k (das 10 recomendadas, quantas o leitor leu depois) e cobertura do catálogo.
</details>

<details>
<summary><b>Qualidade</b>: SQL quebrado não chega à gold</summary>

- **dbt no CI:** o GitHub roda o `dbt build` a cada PR num dataset de teste.
- **Dev e prod:** hoje o `dbt build` local grava na gold que o MCP lê; separar os ambientes.
- **Contratos na gold:** o dbt falha se uma coluna da `dim_obra` mudar de nome ou tipo; protege o MCP.
- **Desempenho:** materializar a view de estantes como tabela (a gold leva ~5 min).
</details>

<details>
<summary><b>Aplicação web</b>: recomendação sem precisar do Claude Desktop</summary>

- Página onde o leitor informa o que leu (foto, Kindle ou título) e recebe o próximo livro com capa e motivo.
</details>

Por que, como e decisões em aberto de cada item: [docs/roadmap.md](docs/roadmap.md)

## Documentação

- [docs/arquitetura.md](docs/arquitetura.md): camadas, tabelas, colunas, o que está construído e o que está planejado
- [docs/regras-de-negocio.md](docs/regras-de-negocio.md): cada regra de negócio com decisão, evidência e data
- [docs/testes.md](docs/testes.md): o que cada teste (Python e dbt) confere e para quê
- [docs/roadmap.md](docs/roadmap.md): cada item do roadmap com por que, como, dependências e decisões em aberto
- [docs/spec-fase-1.md](docs/spec-fase-1.md): spec (SDD) com requisitos e critérios de aceite
- [docs/dicionario-ucsd.md](docs/dicionario-ucsd.md): campos do JSON do UCSD e o preenchimento de cada um

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `ingestao/` | Scripts Python que gravam na bronze (UCSD e Open Library) |
| `dbt/` | Projeto dbt: silver, gold, seeds de gêneros e testes |
| `mcp_server/` | Servidor MCP |
| `tests/` | Testes pytest |
| `docs/` | Arquitetura, regras de negócio, testes, roadmap e specs |
| `data/` | Arquivos locais, fora do Git |

**Stack:** BigQuery (sandbox) · dbt Core 1.12 · Python 3.13 · SDK oficial de MCP · pytest · ruff · GitHub Actions

## Como rodar

```powershell
py -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
gcloud auth application-default login

# ingestão
python -m ingestao.baixar_ucsd --arquivo goodreads_books_young_adult.json.gz
python -m ingestao.carregar_ucsd --arquivo goodreads_books_young_adult.json.gz --limite 0
python -m ingestao.buscar_openlibrary --autor "Stephanie Garber"

# transformação e testes
cd dbt
dbt build
```

## Dados

Os dados de leitores usam o [Goodreads Datasets (UCSD)](https://mengtingwan.github.io/data/goodreads.html), de uso acadêmico e sem redistribuição: os arquivos ficam fora do Git. Os dados da [Open Library](https://openlibrary.org/developers/api) são abertos. Nenhum dado pessoal identificável é versionado neste repositório.
