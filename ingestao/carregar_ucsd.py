"""Carrega arquivos do Goodreads Dataset (UCSD) na camada bronze do BigQuery.

Requisito R2 da spec da fase 1:
- cada linha do arquivo vira uma linha na bronze, com o JSON inteiro em `payload`;
- rodar duas vezes não duplica (WRITE_TRUNCATE substitui a tabela);
- a quantidade de linhas na tabela é conferida com a quantidade enviada.

Uso:
    python -m ingestao.carregar_ucsd                  # 10.000 livros (padrão)
    python -m ingestao.carregar_ucsd --limite 0       # arquivo inteiro
"""

from __future__ import annotations

import argparse
import gzip
import logging
import sys
import uuid
from datetime import UTC, datetime
from pathlib import Path

from google.cloud import bigquery

RAIZ = Path(__file__).resolve().parent.parent
PASTA_ORIGEM = RAIZ / "data" / "ucsd"
DATASET = "bronze"
LOCALIZACAO = "US"

TABELAS = {
    "goodreads_books_children.json.gz": "raw_ucsd_books_children",
    "goodreads_books_young_adult.json.gz": "raw_ucsd_books_young_adult",
    "goodreads_interactions_children.json.gz": "raw_ucsd_interactions_children",
    "goodreads_book_authors.json.gz": "raw_ucsd_authors",
}

SCHEMA = [
    bigquery.SchemaField("payload", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("ds_arquivo_origem", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("id_carga", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("dt_carga", "TIMESTAMP", mode="REQUIRED"),
]

log = logging.getLogger(__name__)


def ler_linhas(arquivo: Path, limite: int | None) -> list[str]:
    """Lê o .json.gz linha por linha e devolve até `limite` linhas não vazias."""
    linhas: list[str] = []
    with gzip.open(arquivo, "rt", encoding="utf-8") as f:
        for linha in f:
            if limite is not None and len(linhas) >= limite:
                break
            linha = linha.strip()
            if linha:
                linhas.append(linha)
    return linhas


def montar_registros(
    linhas: list[str], nome_arquivo: str, id_carga: str, dt_carga: datetime
) -> list[dict]:
    """Transforma cada linha JSON em um registro da bronze, com as colunas de controle."""
    return [
        {
            "payload": linha,
            "ds_arquivo_origem": nome_arquivo,
            "id_carga": id_carga,
            "dt_carga": dt_carga.isoformat(),
        }
        for linha in linhas
    ]


def carregar_no_bigquery(cliente: bigquery.Client, registros: list[dict], tabela_id: str) -> int:
    """Envia os registros por load job (WRITE_TRUNCATE) e devolve o total de linhas na tabela."""
    configuracao = bigquery.LoadJobConfig(
        schema=SCHEMA,
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
    )
    job = cliente.load_table_from_json(registros, tabela_id, job_config=configuracao)
    job.result()
    return cliente.get_table(tabela_id).num_rows


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Carrega arquivos UCSD na bronze do BigQuery.")
    parser.add_argument(
        "--arquivo",
        choices=sorted(TABELAS),
        default="goodreads_books_children.json.gz",
    )
    parser.add_argument(
        "--limite", type=int, default=10_000, help="Máximo de linhas (0 = arquivo inteiro)."
    )
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    caminho = PASTA_ORIGEM / args.arquivo
    if not caminho.exists():
        log.error("Arquivo não encontrado: %s. Rode antes o download (R1).", caminho)
        return 1

    limite = args.limite or None
    id_carga = uuid.uuid4().hex
    dt_carga = datetime.now(UTC)

    try:
        cliente = bigquery.Client()
        conjunto = bigquery.Dataset(f"{cliente.project}.{DATASET}")
        conjunto.location = LOCALIZACAO
        cliente.create_dataset(conjunto, exists_ok=True)

        linhas = ler_linhas(caminho, limite)
        registros = montar_registros(linhas, args.arquivo, id_carga, dt_carga)
        tabela_id = f"{cliente.project}.{DATASET}.{TABELAS[args.arquivo]}"

        log.info("Enviando %d linhas para %s (carga %s)", len(registros), tabela_id, id_carga)
        total = carregar_no_bigquery(cliente, registros, tabela_id)
    except Exception:
        log.exception("Falha na carga")
        return 1

    if total != len(registros):
        log.error("Contagem diferente: enviadas %d, na tabela %d", len(registros), total)
        return 1

    log.info("Carga concluída: %d linhas em %s", total, tabela_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())
