"""Busca livros na API da Open Library e grava as respostas cruas na camada bronze.

Complementa o catálogo do UCSD, que para em 2017-2018.

Duas chamadas, duas tabelas (cada endereço da API tem um formato próprio):
- /search.json  -> bronze.raw_openlibrary_search (uma linha por obra encontrada)
- /works/{key}.json -> bronze.raw_openlibrary_works (uma linha por obra, com a sinopse)

Nada é filtrado aqui: box sets e autores parecidos entram na bronze; quem filtra é a silver.
As cargas são append (WRITE_APPEND): a silver fica com a carga mais recente de cada obra.

Uso:
    python -m ingestao.buscar_openlibrary --autor "Stephanie Garber"
    python -m ingestao.buscar_openlibrary --titulo "Better Than the Movies"
"""

from __future__ import annotations

import argparse
import json
import logging
import sys
import time
import urllib.parse
import urllib.request
import uuid
from datetime import UTC, datetime
from typing import Any

from google.cloud import bigquery

URL_BASE = "https://openlibrary.org"
USER_AGENT = "QualOProximo/0.1 (projeto de estudo; github.com/thaiseamaral/qual-o-proximo)"
PAUSA_ENTRE_CHAMADAS = 1.0  # segundos: a API é gratuita e pede uso moderado
TENTATIVAS = 3
TIMEOUT = 30

DATASET = "bronze"
LOCALIZACAO = "US"
TABELA_BUSCA = "raw_openlibrary_search"
TABELA_OBRAS = "raw_openlibrary_works"

SCHEMA_BUSCA = [
    bigquery.SchemaField("payload", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("ds_termo_busca", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("id_carga", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("dt_carga", "TIMESTAMP", mode="REQUIRED"),
]
SCHEMA_OBRAS = [
    bigquery.SchemaField("payload", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("id_obra_openlibrary", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("id_carga", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("dt_carga", "TIMESTAMP", mode="REQUIRED"),
]

log = logging.getLogger(__name__)


def abrir(requisicao: urllib.request.Request, timeout: int):
    """Faz a chamada HTTP. Fica separada para os testes trocarem por uma resposta simulada."""
    return urllib.request.urlopen(requisicao, timeout=timeout)


def buscar_json(url: str, tentativas: int = TENTATIVAS, pausa: float = PAUSA_ENTRE_CHAMADAS) -> Any:
    """Chama a URL e devolve o JSON. Tenta de novo se falhar (retry), esperando mais a cada vez."""
    requisicao = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for tentativa in range(1, tentativas + 1):
        try:
            with abrir(requisicao, timeout=TIMEOUT) as resposta:
                return json.loads(resposta.read().decode("utf-8"))
        except Exception:
            if tentativa == tentativas:
                raise
            log.warning("Falha em %s (tentativa %d de %d). Tentando de novo.", url, tentativa, tentativas)
            time.sleep(pausa * tentativa)
    return None


def montar_url_busca(autor: str | None, titulo: str | None, limite: int) -> str:
    """Monta a URL do /search.json. fields=* pede todos os campos: a bronze guarda tudo."""
    parametros: dict[str, str | int] = {"fields": "*", "limit": limite}
    if autor:
        parametros["author"] = autor
    if titulo:
        parametros["title"] = titulo
    return f"{URL_BASE}/search.json?{urllib.parse.urlencode(parametros)}"


def montar_url_obra(key: str) -> str:
    """key vem como /works/OL17715454W."""
    return f"{URL_BASE}{key}.json"


def montar_registros_busca(
    docs: list[dict], termo: str, id_carga: str, dt_carga: datetime
) -> list[dict]:
    """Cada obra devolvida pela busca vira uma linha da bronze, com o JSON cru em payload."""
    return [
        {
            "payload": json.dumps(doc, ensure_ascii=False),
            "ds_termo_busca": termo,
            "id_carga": id_carga,
            "dt_carga": dt_carga.isoformat(),
        }
        for doc in docs
    ]


def buscar_obras(keys: list[str], pausa: float = PAUSA_ENTRE_CHAMADAS) -> list[tuple[str, dict]]:
    """Chama o /works de cada obra. Se uma falhar, registra e segue com as outras."""
    obras: list[tuple[str, dict]] = []
    for key in keys:
        time.sleep(pausa)
        try:
            obras.append((key, buscar_json(montar_url_obra(key), pausa=pausa)))
        except Exception:
            log.exception("Não foi possível buscar a obra %s. Seguindo com as demais.", key)
    return obras


def montar_registros_obras(obras: list[tuple[str, dict]], id_carga: str, dt_carga: datetime) -> list[dict]:
    return [
        {
            "payload": json.dumps(obra, ensure_ascii=False),
            "id_obra_openlibrary": key,
            "id_carga": id_carga,
            "dt_carga": dt_carga.isoformat(),
        }
        for key, obra in obras
    ]


def carregar_no_bigquery(
    cliente: bigquery.Client, registros: list[dict], tabela_id: str, schema: list
) -> int:
    """Acrescenta os registros por load job (WRITE_APPEND) e devolve quantas linhas o job gravou."""
    configuracao = bigquery.LoadJobConfig(
        schema=schema,
        write_disposition=bigquery.WriteDisposition.WRITE_APPEND,
    )
    job = cliente.load_table_from_json(registros, tabela_id, job_config=configuracao)
    job.result()
    return job.output_rows or 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Busca livros na Open Library e grava na bronze.")
    parser.add_argument("--autor", help="Nome do autor, ex.: \"Stephanie Garber\"")
    parser.add_argument("--titulo", help="Título do livro")
    parser.add_argument("--limite", type=int, default=50, help="Máximo de obras na busca.")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    if not args.autor and not args.titulo:
        log.error("Informe --autor ou --titulo.")
        return 1

    termo = " | ".join(filter(None, [args.autor, args.titulo]))
    id_carga = uuid.uuid4().hex
    dt_carga = datetime.now(UTC)

    try:
        resposta = buscar_json(montar_url_busca(args.autor, args.titulo, args.limite))
        docs = resposta.get("docs", [])
        log.info("Busca \"%s\": %d obras encontradas", termo, len(docs))
        if not docs:
            return 0

        keys = [doc["key"] for doc in docs if doc.get("key")]
        obras = buscar_obras(keys)

        cliente = bigquery.Client()
        conjunto = bigquery.Dataset(f"{cliente.project}.{DATASET}")
        conjunto.location = LOCALIZACAO
        cliente.create_dataset(conjunto, exists_ok=True)

        registros_busca = montar_registros_busca(docs, termo, id_carga, dt_carga)
        registros_obras = montar_registros_obras(obras, id_carga, dt_carga)

        gravadas_busca = carregar_no_bigquery(
            cliente, registros_busca, f"{cliente.project}.{DATASET}.{TABELA_BUSCA}", SCHEMA_BUSCA
        )
        gravadas_obras = carregar_no_bigquery(
            cliente, registros_obras, f"{cliente.project}.{DATASET}.{TABELA_OBRAS}", SCHEMA_OBRAS
        )
    except Exception:
        log.exception("Falha na busca ou na carga")
        return 1

    if gravadas_busca != len(registros_busca) or gravadas_obras != len(registros_obras):
        log.error(
            "Contagem diferente: busca %d/%d, obras %d/%d",
            gravadas_busca, len(registros_busca), gravadas_obras, len(registros_obras),
        )
        return 1

    log.info(
        "Carga %s concluída: %d obras em %s e %d em %s",
        id_carga, gravadas_busca, TABELA_BUSCA, gravadas_obras, TABELA_OBRAS,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
