"""Servidor MCP do Qual o Próximo?

Expõe ferramentas de consulta ao catálogo de livros (camada silver do BigQuery; passa para a gold quando ela existir)
para um agente de IA, como o Claude Desktop.

Rodar manualmente (para testar se sobe sem erro):
    python -m mcp_server.servidor
"""

from __future__ import annotations

import os
from typing import Any

from google.cloud import bigquery
from mcp.server.mcpserver import MCPServer

DATASET_SILVER = os.environ.get("QOP_DATASET_SILVER", "silver")
LIMITE_PADRAO = 5
LIMITE_MAXIMO = 20
TAMANHO_DESCRICAO = 300

servidor = MCPServer(
    name="qual-o-proximo",
    instructions=(
        "Catálogo de livros infantis e jovem adulto do Goodreads. "
        "Use buscar_obra para procurar por tema ou título, e livros_do_autor para procurar por autor."
    ),
)

_cliente: bigquery.Client | None = None


def obter_cliente() -> bigquery.Client:
    """Cria o cliente do BigQuery só na primeira vez que for usado."""
    global _cliente
    if _cliente is None:
        _cliente = bigquery.Client()
    return _cliente


def limitar(limite: int) -> int:
    """Mantém o limite entre 1 e LIMITE_MAXIMO, para não estourar a resposta nem a cota."""
    return max(1, min(limite, LIMITE_MAXIMO))


def cortar_texto(texto: str | None, tamanho: int = TAMANHO_DESCRICAO) -> str | None:
    """Corta textos longos (como descrições) e indica o corte com reticências."""
    if texto is None or len(texto) <= tamanho:
        return texto
    return texto[:tamanho].rstrip() + "..."


def formatar_livros(linhas: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Transforma as linhas do BigQuery no formato que o agente recebe."""
    return [
        {
            "id_livro": linha["id_livro"],
            "titulo": linha["ds_titulo"],
            "autores": linha.get("ds_autores"),
            "ano_publicacao": linha.get("nr_ano_publicacao"),
            "nota_media": linha.get("vlr_nota_media"),
            "qt_avaliacoes": linha.get("qt_avaliacoes"),
            "descricao": cortar_texto(linha.get("ds_descricao")),
        }
        for linha in linhas
    ]


def montar_sql(filtro: str) -> str:
    """Monta a consulta de livros com o nome dos autores.

    O `filtro` é sempre um texto fixo escrito aqui no código. O que o usuário digita
    entra só pelo parâmetro @termo, nunca colado no SQL (evita SQL injection).
    """
    projeto = obter_cliente().project
    base = f"`{projeto}.{DATASET_SILVER}"
    return f"""
        with autores_por_livro as (
            select
                ponte.id_livro,
                string_agg(autor.ds_nome, ', ' order by ponte.nr_ordem_autor) as ds_autores
            from {base}.stg_ucsd__book_authors` as ponte
            inner join {base}.stg_ucsd__authors` as autor
                on autor.id_autor = ponte.id_autor
            group by ponte.id_livro
        )
        select
            livro.id_livro,
            livro.ds_titulo,
            autores.ds_autores,
            livro.nr_ano_publicacao,
            livro.vlr_nota_media,
            livro.qt_avaliacoes,
            livro.ds_descricao
        from {base}.stg_ucsd__books` as livro
        left join autores_por_livro as autores
            on autores.id_livro = livro.id_livro
        where {filtro}
        order by livro.qt_avaliacoes desc nulls last
        limit @limite
    """


def consultar(filtro: str, termo: str, limite: int) -> list[dict[str, Any]]:
    """Roda a consulta com parâmetros e devolve os livros formatados."""
    configuracao = bigquery.QueryJobConfig(
        query_parameters=[
            bigquery.ScalarQueryParameter("termo", "STRING", termo),
            bigquery.ScalarQueryParameter("limite", "INT64", limitar(limite)),
        ]
    )
    linhas = obter_cliente().query(montar_sql(filtro), job_config=configuracao).result()
    return formatar_livros([dict(linha) for linha in linhas])


@servidor.tool()
def buscar_obra(termo: str, limite: int = LIMITE_PADRAO) -> list[dict[str, Any]]:
    """Procura livros cujo título ou descrição contenham o termo.

    Use para perguntas como "livros sobre dragões" ou "tem algum livro chamado Dog Heaven?".
    O catálogo está em inglês: traduza o termo para inglês antes de buscar.
    Devolve os livros mais avaliados primeiro.
    """
    filtro = (
        "lower(livro.ds_titulo) like concat('%', lower(@termo), '%') "
        "or lower(livro.ds_descricao) like concat('%', lower(@termo), '%')"
    )
    return consultar(filtro, termo, limite)


@servidor.tool()
def livros_do_autor(nome: str, limite: int = LIMITE_PADRAO) -> list[dict[str, Any]]:
    """Procura livros de um autor pelo nome (basta parte do nome).

    Use para perguntas como "livros da Cynthia Rylant".
    """
    filtro = "lower(autores.ds_autores) like concat('%', lower(@termo), '%')"
    return consultar(filtro, nome, limite)


if __name__ == "__main__":
    servidor.run()
