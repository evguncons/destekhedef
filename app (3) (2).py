from pathlib import Path
from tempfile import mkdtemp

import requests
import streamlit as st
from panel_component import register_panel

ROOT = Path(__file__).resolve().parent
ENDPOINT = 'https://script.google.com/macros/s/AKfycbyii3UgQxR3Y3DUdPO6RO3S8Y8GS3DwIlx267txMHHnWNKE_WO6XOOG_D3mS5vtn91G/exec'
MAX_REQUEST_BYTES = 256000
ERROR = {"ok": False, "error": {"code": "UPSTREAM", "message": "Apps Script bağlantısı kurulamadı. Web uygulaması dağıtımını kontrol edin."}}
TIMEOUT = {"ok": False, "error": {"code": "BACKEND_TIMEOUT", "message": "Apps Script zamanında yanıt vermedi. Aynı dosyayla kaldığınız yerden devam edebilirsiniz."}}
NOT_JSON = {"ok": False, "error": {"code": "UPSTREAM", "message": "Apps Script JSON yerine bir sayfa döndürdü. Dağıtım erişiminin 'Herkes' olduğunu kontrol edin."}}


@st.cache_resource
def component_directory(html_path, modified_at):
    folder = Path(mkdtemp(prefix="hedef-component-"))
    (folder / "index.html").write_bytes(Path(html_path).read_bytes())
    return str(folder)


@st.cache_resource
def has_bridge(html_path, modified_at):
    return "window.streamlitPanel = request" in Path(html_path).read_text(encoding="utf-8-sig")


@st.cache_resource
def http_session():
    # Keep-alive: every panel request reuses the TLS connections to Apps Script.
    session = requests.Session()
    session.mount("https://", requests.adapters.HTTPAdapter(pool_connections=4, pool_maxsize=16))
    return session


def call_backend(body):
    if not isinstance(body, str) or len(body.encode("utf-8")) > MAX_REQUEST_BYTES:
        return ERROR
    try:
        upstream = http_session().post(ENDPOINT, data=body.encode("utf-8"),
                                       headers={"Content-Type": "application/json"},
                                       timeout=(10, 370))
        upstream.raise_for_status()
        value = upstream.json()
    except requests.Timeout:
        return TIMEOUT
    except ValueError:
        return NOT_JSON
    except requests.RequestException:
        return ERROR
    return value if isinstance(value, dict) and isinstance(value.get("ok"), bool) else ERROR


def handle_panel_event():
    # Runs before the rerun, so the panel is rendered once with the fresh answer
    # (no second rerun and no re-sending of the previous answer).
    event = st.session_state.get("hedef_panel")
    if not isinstance(event, dict) or not isinstance(event.get("id"), str):
        return
    previous = st.session_state.get("panel_response")
    if previous and previous["id"] == event["id"]:
        return
    st.session_state.panel_response = {"id": event["id"], "result": call_backend(event.get("request"))}


st.set_page_config(page_title="HEDEF AVM ŞİKAYET PANELİ", page_icon="🏆", layout="wide")
st.html('''
<style>
header[data-testid="stHeader"], footer, #MainMenu, .stDeployButton { display:none; }
body, [data-testid="stMain"] { overflow:hidden; margin:0; }
.block-container { padding:0!important; margin:0!important; max-width:100%!important; }
iframe[title$=".hedef_panel"] { position:fixed; inset:0; width:100vw; height:100dvh!important; border:0; z-index:999999; }
/* Streamlit, arka uç yanıtı beklerken paneli soluklaştırır (data-stale); panel kendi yükleme göstergesini kullandığı için kapatılır. */
[data-stale="true"] { opacity:1!important; transition:none!important; }
[data-testid="stStatusWidget"] { display:none!important; }
</style>
''')
html = ROOT / "index.html"
if not html.is_file():
    html = ROOT / "panel" / "index.html"
if not html.is_file():
    st.error("Paketteki index.html dosyasını Python dosyasıyla aynı klasöre yükleyin.")
    st.stop()
modified_at = html.stat().st_mtime_ns
if not has_bridge(str(html), modified_at):
    st.error("Bu HTML dosyası Streamlit bağlantısını içermiyor. Paketteki index.html dosyasını yükleyin.")
    st.stop()
panel = register_panel(component_directory(str(html), modified_at))
panel(response=st.session_state.get("panel_response"), key="hedef_panel", default=None,
      on_change=handle_panel_event)
