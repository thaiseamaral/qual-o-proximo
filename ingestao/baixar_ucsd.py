"""Baixa o recorte Children do Goodreads Dataset (UCSD) para data/ucsd/.

Requisito R1 da spec da fase 1:
- rodar duas vezes não baixa de novo o que já existe;
- se o download falhar, registra o erro e termina com código diferente de 0.
"""

from __future__ import annotations

import logging
import shutil
import sys
import urllib.request
from pathlib import Path

URL_BASE = "https://mcauleylab.ucsd.edu/public_datasets/gdrive/goodreads/byGenre/"
ARQUIVOS = [
    "goodreads_books_children.json.gz",
    "goodreads_interactions_children.json.gz",
]
RAIZ = Path(__file__).resolve().parent.parent
PASTA_DESTINO = RAIZ / "data" / "ucsd"

log = logging.getLogger(__name__)


def baixar_arquivo(url: str, destino: Path) -> bool:
    """Baixa `url` para `destino`.

    Retorna True se baixou e False se o arquivo já existia.
    O download vai primeiro para um arquivo `.parcial`; só quando termina
    inteiro ele recebe o nome final. Assim, um download interrompido nunca
    é confundido com um arquivo completo.
    """
    if destino.exists() and destino.stat().st_size > 0:
        log.info("Já existe, pulando: %s", destino.name)
        return False

    destino.parent.mkdir(parents=True, exist_ok=True)
    parcial = destino.with_name(destino.name + ".parcial")

    log.info("Baixando %s", url)
    try:
        with urllib.request.urlopen(url, timeout=60) as resposta, open(parcial, "wb") as saida:
            shutil.copyfileobj(resposta, saida, length=1024 * 1024)
    except Exception:
        parcial.unlink(missing_ok=True)
        raise

    parcial.replace(destino)
    tamanho_mb = destino.stat().st_size / 1_000_000
    log.info("Concluído: %s (%.1f MB)", destino.name, tamanho_mb)
    return True


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    try:
        for nome in ARQUIVOS:
            baixar_arquivo(URL_BASE + nome, PASTA_DESTINO / nome)
    except Exception:
        log.exception("Falha no download")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
