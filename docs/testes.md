# Testes do projeto

Dois tipos de teste, em lugares diferentes:

| Tipo | Testa | Onde roda |
| --- | --- | --- |
| **pytest** | O código Python: os scripts de ingestão e o servidor MCP | No CI a cada PR e no computador (`pytest`) |
| **Testes do dbt** | Os dados: o que está gravado na silver e na gold | No `dbt build` (ainda não roda no CI) |

E um verificador de padrão do código:

| Ferramenta | O que faz |
| --- | --- |
| **ruff** | Lê o código sem rodar e aponta o que foge do padrão: import sem uso, variável esquecida, jeito antigo de escrever |

---

## pytest: o código faz o que deveria?

Nenhum teste chama a internet nem o BigQuery: as respostas são simuladas. Assim o CI roda em segundos e não depende da API estar no ar.

### Download do UCSD (`test_baixar_ucsd.py`)

| Teste | Nome no código (`test_...`) | Para quê |
| --- | --- | --- |
| Se o arquivo já existe, não baixa de novo | `pula_quando_arquivo_ja_existe` | Rodar duas vezes não desperdiça download |
| Se não existe, baixa | `baixa_quando_arquivo_nao_existe` | O caminho normal funciona |
| Se o download falha no meio, não sobra arquivo pela metade | `falha_nao_deixa_arquivo_incompleto` | Um arquivo incompleto nunca é confundido com um completo |
| Se falha, o script termina com erro (código 1) | `main_retorna_1_quando_falha` | Quem roda (ou um orquestrador) percebe que deu errado |
| Com `--arquivo`, baixa só o arquivo escolhido | `main_baixa_so_o_arquivo_escolhido` | O parâmetro funciona |

### Carga do UCSD na bronze (`test_carregar_ucsd.py`)

| Teste | Nome no código (`test_...`) | Para quê |
| --- | --- | --- |
| Com limite 2, lê só 2 linhas | `ler_linhas_respeita_o_limite` | O `--limite` funciona (carga de amostra) |
| Sem limite, lê o arquivo inteiro | `ler_linhas_sem_limite_le_o_arquivo_inteiro` | A carga completa não corta linhas |
| Linhas vazias são puladas | `ler_linhas_pula_linhas_vazias` | Não entra linha em branco na bronze |
| Cada linha vira um registro com o JSON inteiro e o controle da carga (arquivo de origem, id e data da carga) | `montar_registros_guarda_o_json_inteiro_e_o_controle_da_carga` | A bronze guarda o dado cru e é rastreável |
| Sem o arquivo, termina com erro | `main_sem_o_arquivo_termina_com_erro` | Avisa que falta rodar o download antes |

A contagem também é conferida **na execução real**: o script compara as linhas enviadas com as linhas que o BigQuery gravou e termina com erro se forem diferentes.

### Busca na Open Library (`test_buscar_openlibrary.py`)

| Teste | Nome no código (`test_...`) | Para quê |
| --- | --- | --- |
| A URL de busca pede todos os campos e leva o autor | `url_de_busca_por_autor_pede_todos_os_campos` | A bronze recebe a resposta completa |
| A URL da obra é montada a partir da key | `url_da_obra_usa_a_key` | A chamada da sinopse vai para o endereço certo |
| Falha duas vezes e funciona na terceira | `buscar_json_tenta_de_novo_e_depois_funciona` | O retry funciona |
| Falha nas três tentativas e desiste com erro | `buscar_json_desiste_depois_das_tentativas` | O script não fica tentando para sempre |
| Toda chamada leva o `User-Agent` do projeto | `buscar_json_se_identifica_com_user_agent` | A Open Library pede que a aplicação se identifique |
| Uma obra com erro não derruba as outras | `obra_com_erro_nao_derruba_as_outras` | Uma falha isolada não perde a carga inteira |
| O registro da busca guarda o JSON cru e o termo buscado | `registros_da_busca_guardam_o_json_cru` | A bronze é um espelho da API, e dá para saber por que a obra entrou |
| O registro da obra guarda a key | `registros_das_obras_guardam_a_key` | A silver consegue juntar a sinopse com a busca |
| Sem autor nem título, termina com erro | `main_sem_autor_nem_titulo_termina_com_erro` | Não roda uma busca vazia |

### Servidor MCP (`test_servidor.py`)

| Teste | Nome no código (`test_...`) | Para quê |
| --- | --- | --- |
| O limite fica entre 1 e 20 | `limitar_mantem_entre_1_e_o_maximo` | O Claude nunca recebe uma resposta gigante (custo e cota) |
| Texto curto fica igual; longo ganha "..."; nulo continua nulo | `cortar_texto_* (3 testes)` | A sinopse enviada ao Claude é cortada sem quebrar |
| As colunas da gold viram os nomes que o Claude recebe | `formatar_livros_renomeia_e_corta_descricao` | O formato da resposta não muda sem querer |
| O servidor expõe exatamente as duas ferramentas | `servidor_expoe_as_duas_ferramentas` | Uma ferramenta não some nem aparece sem querer |

### Estrutura do projeto (`test_estrutura.py`)

| Teste | Nome no código (`test_...`) | Para quê |
| --- | --- | --- |
| As pastas principais existem | `pastas_principais_existem` | Ninguém apaga uma parte do projeto sem querer |
| As camadas silver e gold existem no dbt | `camadas_do_dbt_existem` | Idem, para as camadas |
| A spec da fase 1 existe | `spec_da_fase_1_existe` | A documentação SDD continua no lugar |

---

## Testes do dbt: o dado está certo?

Rodam a cada `dbt build`, logo depois de cada modelo ser criado. Se um teste falha, os modelos que dependem dele não são criados.

| Tipo | O que confere | Exemplo no projeto |
| --- | --- | --- |
| `unique` | Não tem linha repetida | Uma linha por obra na gold; um livro por linha na silver |
| `not_null` | O campo nunca vem vazio | Toda obra tem `fl_apto_recomendacao` preenchido |
| `relationships` | Todo id aponta para algo que existe | Todo autor da ponte livro-autor existe na tabela de autores |
| `accepted_values` | Só valores permitidos | `ds_faixa_nota` só aceita Excelente, Muito boa, Boa, Regular e Sem nota; `ds_fonte` só ucsd ou openlibrary |
| `severity: warn` | Avisa sem bloquear | 5 autores sem nome e 1 livro sem título **na própria fonte**: ficam documentados e aparecem como aviso a cada execução |

Quantidade por camada:

| Camada | Testes |
| --- | --- |
| Silver UCSD | 15 (2 como aviso) |
| Silver Open Library | 4 |
| Seeds de gênero | 4 |
| Gold | 14 |
