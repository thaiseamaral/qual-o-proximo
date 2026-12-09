import io
import json
from datetime import UTC, datetime

import pytest

from ingestao import buscar_openlibrary as ol


def resposta(dados):
    """Simula a resposta da API: um arquivo em memória com o JSON."""
    return io.BytesIO(json.dumps(dados).encode("utf-8"))


def test_url_de_busca_por_autor_pede_todos_os_campos():
    url = ol.montar_url_busca("Stephanie Garber", None, 20)

    assert url.startswith("https://openlibrary.org/search.json?")
    assert "author=Stephanie+Garber" in url
    assert "fields=%2A" in url
    assert "limit=20" in url


def test_url_da_obra_usa_a_key():
    assert ol.montar_url_obra("/works/OL17715454W") == "https://openlibrary.org/works/OL17715454W.json"


def test_buscar_json_tenta_de_novo_e_depois_funciona(monkeypatch):
    chamadas = {"n": 0}

    def abrir_falha_duas_vezes(requisicao, timeout):
        chamadas["n"] += 1
        if chamadas["n"] < 3:
            raise OSError("rede caiu")
        return resposta({"ok": True})

    monkeypatch.setattr(ol, "abrir", abrir_falha_duas_vezes)

    assert ol.buscar_json("http://exemplo", pausa=0) == {"ok": True}
    assert chamadas["n"] == 3


def test_buscar_json_desiste_depois_das_tentativas(monkeypatch):
    def abrir_sempre_falha(requisicao, timeout):
        raise OSError("rede caiu")

    monkeypatch.setattr(ol, "abrir", abrir_sempre_falha)

    with pytest.raises(OSError):
        ol.buscar_json("http://exemplo", tentativas=2, pausa=0)


def test_buscar_json_se_identifica_com_user_agent(monkeypatch):
    cabecalhos = {}

    def abrir_e_guardar(requisicao, timeout):
        cabecalhos.update(requisicao.headers)
        return resposta({})

    monkeypatch.setattr(ol, "abrir", abrir_e_guardar)
    ol.buscar_json("http://exemplo", pausa=0)

    assert cabecalhos["User-agent"] == ol.USER_AGENT


def test_obra_com_erro_nao_derruba_as_outras(monkeypatch):
    def abrir_falha_numa(requisicao, timeout):
        if "OL2W" in requisicao.full_url:
            raise OSError("erro nesta obra")
        return resposta({"description": "sinopse"})

    monkeypatch.setattr(ol, "abrir", abrir_falha_numa)

    obras = ol.buscar_obras(["/works/OL1W", "/works/OL2W", "/works/OL3W"], pausa=0)

    assert [key for key, _ in obras] == ["/works/OL1W", "/works/OL3W"]


def test_registros_da_busca_guardam_o_json_cru():
    dt = datetime(2026, 12, 9, tzinfo=UTC)
    docs = [{"key": "/works/OL1W", "title": "Caraval"}]

    registros = ol.montar_registros_busca(docs, "Stephanie Garber", "carga1", dt)

    assert json.loads(registros[0]["payload"]) == docs[0]
    assert registros[0]["ds_termo_busca"] == "Stephanie Garber"
    assert registros[0]["id_carga"] == "carga1"


def test_registros_das_obras_guardam_a_key():
    dt = datetime(2026, 12, 9, tzinfo=UTC)

    registros = ol.montar_registros_obras([("/works/OL1W", {"description": "x"})], "carga1", dt)

    assert registros[0]["id_obra_openlibrary"] == "/works/OL1W"
    assert json.loads(registros[0]["payload"]) == {"description": "x"}


def test_main_sem_autor_nem_titulo_termina_com_erro():
    assert ol.main([]) == 1
