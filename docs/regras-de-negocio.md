# Regras de negócio

Registro das regras da camada gold (`gold.dim_obra`): o que foi decidido, por quê e com qual evidência. Cada regra foi validada com uma consulta nos dados antes de virar código. O SQL cita o número da regra (ex.: `RN12`).

## Princípios

| Princípio | Decisão |
| --- | --- |
| Camadas | Bronze guarda o dado cru; silver limpa e documenta cada fonte, sem decidir; gold aplica as regras de negócio |
| Consumo | O MCP e a aplicação leem **só da gold** |
| Achados da fonte | Viram teste com `severity: warn` e ficam documentados no modelo, em vez de serem apagados |

## Regras

| # | Regra | Decisão | Evidência | Data |
| --- | --- | --- | --- | --- |
| RN01 | Grão da gold | Uma linha por **obra**, e não por edição | 214.812 edições viram 113.642 obras; 0 livros sem obra; uma obra chega a ter 399 edições | 08/12/2026 |
| RN02 | Edição representante | A mais avaliada; desempate: tem sinopse, depois menor `id_livro` | 117 obras tinham empate no topo: sem desempate fixo, a capa e a sinopse mudariam a cada execução | 08/12/2026 |
| RN03 | Avaliações da obra | Soma das edições | Só 94 de 35.735 obras com várias edições têm a mesma quantidade em todas: a quantidade é de cada edição | 08/12/2026 |
| RN04 | Nota da obra | Média ponderada pelas avaliações; sem avaliações, nota da representante | 97,5% das obras com várias edições têm a mesma nota em todas: a nota já é da obra, e a média ponderada funciona nos dois casos | 08/12/2026 |
| RN05 | Recorte da obra (UCSD) | Infantil / jovem adulto se **pelo menos uma** edição for | Uma obra pode ter edições em recortes diferentes | 08/12/2026 |
| RN06 | Gênero (UCSD) | De-para de estantes para 14 gêneros (seed `genero_estante`) | Das 80 estantes mais usadas no jovem adulto, a maioria é ruído (to-read, owned, kindle); a conferência trouxe distopia, suspense, LGBTQIA+ e outros fora do top 80 | 08/12/2026 |
| RN07 | Corte de gênero (UCSD) | Estantes somadas por gênero; entra o gênero com ≥ 10% dos leitores do maior gênero e ≥ 5 leitores | Caraval: romance 16% entra, mistério 6,5% sai. Limite conhecido: Twilight não tem a estante `romance` na fonte e fica sem Romance | 08/12/2026 |
| RN08 | Romantasia | `fl_romantasia` = tem Fantasia e Romance | A romantasia é a combinação dos dois gêneros, e o termo é posterior aos dados de 2017 | 08/12/2026 |
| RN09 | Avaliação confiável | Fonte UCSD e 50 avaliações ou mais | 25.085 de 34.916 obras jovem adulto (72%) passam do corte | 08/12/2026 |
| RN10 | Faixa de nota | Excelente ≥ 4,20 · Muito boa ≥ 4,00 · Boa ≥ 3,70 · Regular · Sem nota | Cortes tirados dos decis: 90% das notas confiáveis ficam entre 3,39 e 4,23, então cortes redondos poriam tudo na mesma faixa | 08/12/2026 |
| RN11 | Apto a recomendar | Tem título e sinopse e não é box set | 88% das obras são aptas (92,5% no jovem adulto). Sem sinopse não há como explicar a recomendação | 08/12/2026 |
| RN12 | Casamento entre fontes | Obra da Open Library com pelo menos 1 ISBN em comum com o UCSD é a mesma obra; **o UCSD vence** | Caraval casou por 17 ISBNs e Legendary por 4; nenhum casamento ambíguo. Limite: obra sem ISBN em comum apareceria duas vezes (melhoria futura: título + autor) | 09/12/2026 |
| RN13 | Nota da Open Library | Nunca é confiável | Caraval tem 60 avaliações na Open Library e 37.802 no UCSD | 09/12/2026 |
| RN14 | Gênero (Open Library) | De-para de assuntos (seed `genero_assunto`); entra o gênero com pelo menos um assunto | Os assuntos não têm contagem, então o corte de 10% não se aplica. Já vêm "Romantasy" e "Fantasy Romance" | 09/12/2026 |
| RN15 | Faixa etária (Open Library) | Assunto com "young adult" → jovem adulto; "children" ou "juvenile" → infantil | Equivalente ao recorte do UCSD | 09/12/2026 |
| RN16 | Box sets | Coleções (assunto `book_set`) não são aptas | "Caraval / Legendary / Finale" seria recomendado como um livro | 09/12/2026 |
| RN17 | Cargas da API | Bronze em append; a silver fica com a carga mais recente de cada obra | Rebuscar uma autora traz livros novos; a versão mais recente é a que vale | 09/12/2026 |

## Pendentes

| Assunto | Situação |
| --- | --- |
| Cache-aside | Olhar a gold antes de chamar a API. Entra no fluxo da aplicação |
| TTL | De quanto em quanto tempo rebuscar uma autora na API |
| Corte de 50 avaliações | Revisar: Legendary é confiável com 78 avaliações |
| Casamento por título + autor | Para obras nas duas fontes sem ISBN em comum |
| Herdar da série | Obras da Open Library com poucos assuntos (Finale, Spectacular) ficam sem gênero ou sem faixa etária; poderiam herdar da série no UCSD (Caraval) |
| Desempenho | A view de estantes lê o JSON de 200 mil livros a cada execução e a `dim_obra` leva ~5 min; materializar `stg_ucsd__book_shelves` como tabela |
| Ambientes | Separar dev e prod: hoje o `dbt build` local grava nos mesmos datasets que o MCP lê |
