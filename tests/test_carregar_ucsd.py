import io

import pytest

from ingestao import baixar_ucsd
from ingestao.baixar_ucsd import baixar_arquivo


def test_pula_quando_arquivo_ja_existe(tmp_path):
    destino = tmp_path / "livros.json.gz"
    destino.write_bytes(b"conteudo antigo")

    baixou = baixar_arquivo("http://nao-deve-ser-chamado", destino)

    assert baixou is False
    assert destino.read_bytes() == b"conteudo antigo"


def test_baixa_quando_arquivo_nao_existe(tmp_path, monkeypatch):
    destino = tmp_path / "ucsd" / "livros.json.gz"
    monkeypatch.setattr(
        baixar_ucsd.urllib.request, "urlopen", lambda url, timeout: io.BytesIO(b"dados novos")
    )

    baixou = baixar_arquivo("http://exemplo", destino)

    assert baixou is True
    assert destino.read_bytes() == b"dados novos"


def test_falha_nao_deixa_arquivo_incompleto(tmp_path, monkeypatch):
    destino = tmp_path / "livros.json.gz"

    def falhar(url, timeout):
        raise OSError("sem internet")

    monkeypatch.setattr(baixar_ucsd.urllib.request, "urlopen", falhar)

    with pytest.raises(OSError):
        baixar_arquivo("http://exemplo", destino)

    assert not destino.exists()
    assert not (tmp_path / "livros.json.gz.parcial").exists()


def test_main_retorna_1_quando_falha(tmp_path, monkeypatch):
    def falhar(url, timeout):
        raise OSError("sem internet")

    monkeypatch.setattr(baixar_ucsd, "PASTA_DESTINO", tmp_path)
    monkeypatch.setattr(baixar_ucsd.urllib.request, "urlopen", falhar)

    assert baixar_ucsd.main([]) == 1


def test_main_baixa_so_o_arquivo_escolhido(tmp_path, monkeypatch):
    urls_chamadas = []

    def falso_urlopen(url, timeout):
        urls_chamadas.append(url)
        return io.BytesIO(b"dados")

    monkeypatch.setattr(baixar_ucsd, "PASTA_DESTINO", tmp_path)
    monkeypatch.setattr(baixar_ucsd.urllib.request, "urlopen", falso_urlopen)

    assert baixar_ucsd.main(["--arquivo", "goodreads_book_authors.json.gz"]) == 0
    assert urls_chamadas == [baixar_ucsd.URL_GERAL + "goodreads_book_authors.json.gz"]
