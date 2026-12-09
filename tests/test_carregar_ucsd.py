import gzip
import json
from datetime import UTC, datetime

from ingestao import carregar_ucsd


def criar_arquivo(pasta, linhas):
    """Cria um .json.gz pequeno, no mesmo formato dos arquivos do UCSD."""
    arquivo = pasta / "livros.json.gz"
    with gzip.open(arquivo, "wt", encoding="utf-8") as f:
        f.write("\n".join(linhas))
    return arquivo


def test_ler_linhas_respeita_o_limite(tmp_path):
    arquivo = criar_arquivo(tmp_path, ['{"id": 1}', '{"id": 2}', '{"id": 3}'])

    assert carregar_ucsd.ler_linhas(arquivo, limite=2) == ['{"id": 1}', '{"id": 2}']


def test_ler_linhas_sem_limite_le_o_arquivo_inteiro(tmp_path):
    arquivo = criar_arquivo(tmp_path, ['{"id": 1}', '{"id": 2}', '{"id": 3}'])

    assert len(carregar_ucsd.ler_linhas(arquivo, limite=None)) == 3


def test_ler_linhas_pula_linhas_vazias(tmp_path):
    arquivo = criar_arquivo(tmp_path, ['{"id": 1}', "", "   ", '{"id": 2}'])

    assert carregar_ucsd.ler_linhas(arquivo, limite=None) == ['{"id": 1}', '{"id": 2}']


def test_montar_registros_guarda_o_json_inteiro_e_o_controle_da_carga():
    dt = datetime(2026, 12, 9, tzinfo=UTC)

    registros = carregar_ucsd.montar_registros(['{"book_id": "1"}'], "livros.json.gz", "carga1", dt)

    assert json.loads(registros[0]["payload"]) == {"book_id": "1"}
    assert registros[0]["ds_arquivo_origem"] == "livros.json.gz"
    assert registros[0]["id_carga"] == "carga1"
    assert registros[0]["dt_carga"] == dt.isoformat()


def test_main_sem_o_arquivo_termina_com_erro(tmp_path, monkeypatch):
    monkeypatch.setattr(carregar_ucsd, "PASTA_ORIGEM", tmp_path)

    assert carregar_ucsd.main(["--arquivo", "goodreads_books_children.json.gz"]) == 1
