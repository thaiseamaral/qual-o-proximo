import asyncio

from mcp_server import servidor


def test_limitar_mantem_entre_1_e_o_maximo():
    assert servidor.limitar(0) == 1
    assert servidor.limitar(5) == 5
    assert servidor.limitar(1000) == servidor.LIMITE_MAXIMO


def test_cortar_texto_curto_fica_igual():
    assert servidor.cortar_texto("curto", tamanho=10) == "curto"


def test_cortar_texto_longo_ganha_reticencias():
    assert servidor.cortar_texto("abcdefghij", tamanho=4) == "abcd..."


def test_cortar_texto_nulo_continua_nulo():
    assert servidor.cortar_texto(None) is None


def test_formatar_livros_renomeia_e_corta_descricao():
    linhas = [
        {
            "id_obra": "89378",
            "ds_generos": ["Fantasia", "Romance"],
            "ds_titulo": "Dog Heaven",
            "ds_autores": "Cynthia Rylant",
            "nr_ano_publicacao": 1995,
            "vlr_nota_media": 4.29,
            "qt_avaliacoes": 1000,
            "ds_descricao": "x" * 500,
        }
    ]

    resultado = servidor.formatar_livros(linhas)

    assert resultado[0]["titulo"] == "Dog Heaven"
    assert resultado[0]["autores"] == "Cynthia Rylant"
    assert resultado[0]["generos"] == ["Fantasia", "Romance"]
    assert len(resultado[0]["descricao"]) == servidor.TAMANHO_DESCRICAO + 3


def test_servidor_expoe_as_duas_ferramentas():
    ferramentas = asyncio.run(servidor.servidor.list_tools())

    assert {ferramenta.name for ferramenta in ferramentas} == {"buscar_obra", "livros_do_autor"}
