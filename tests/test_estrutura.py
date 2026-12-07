from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent


def test_pastas_principais_existem():
    for pasta in ["docs", "ingestao", "dbt", "mcp_server", "tests"]:
        assert (RAIZ / pasta).is_dir(), f"Pasta ausente: {pasta}"


def test_camadas_do_dbt_existem():
    for camada in ["staging", "core", "features", "serving"]:
        caminho = RAIZ / "dbt" / "models" / camada
        assert caminho.is_dir(), f"Camada do dbt ausente: {camada}"


def test_spec_da_fase_1_existe():
    assert (RAIZ / "docs" / "spec-fase-1.md").is_file()