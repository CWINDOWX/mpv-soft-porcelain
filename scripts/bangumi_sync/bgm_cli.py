import contextlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

try:
    import msvcrt
except ImportError:
    msvcrt = None

try:
    import fcntl
except ImportError:
    fcntl = None

USER_AGENT = "mpv-lazy-bangumi-sync/1.0 (https://github.com/bangumi/api)"
DEFAULT_API_BASE = "https://api.bgm.tv"
API_BASE = DEFAULT_API_BASE


def normalize_api_base(raw):
    if raw is None:
        return None
    s = str(raw).strip().rstrip("/")
    if not s or any(ch.isspace() for ch in s):
        return None
    if not re.match(r"^https?://", s, flags=re.I):
        s = "https://" + s
    try:
        parsed = urllib.parse.urlparse(s)
    except Exception:
        return None
    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc:
        return None
    host = parsed.hostname or ""
    if not host or ("." not in host and host.lower() != "localhost"):
        return None
    # Preserve optional base path prefix without trailing slash, drop query/fragment
    clean_path = (parsed.path or "").rstrip("/")
    return f"{parsed.scheme.lower()}://{parsed.netloc}{clean_path}"


def load_api_base(cfg_dir):
    for rel in ("saved-bangumi-prefs.json", os.path.join("_cache", "bangumi-sync-pref.json")):
        pref = load_json(os.path.join(cfg_dir, rel), {})
        if isinstance(pref, dict):
            norm = normalize_api_base(pref.get("api_base"))
            if norm:
                return norm
    return DEFAULT_API_BASE


def out_json(obj):
    sys.stdout.buffer.write((json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8"))
    sys.stdout.buffer.flush()


def load_json(path, default):
    try:
        with open(path, "r", encoding="utf-8-sig") as f:
            data = json.load(f)
            return data if isinstance(data, type(default)) else default
    except Exception:
        return default


def save_json(path, data):
    parent = os.path.dirname(os.path.abspath(path))
    os.makedirs(parent, exist_ok=True)
    tmp_path = f"{path}.{os.getpid()}.{time.time_ns()}.tmp"
    try:
        with open(tmp_path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, path)
    finally:
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass


@contextlib.contextmanager
def file_lock(lock_path, timeout=5.0):
    parent = os.path.dirname(os.path.abspath(lock_path))
    os.makedirs(parent, exist_ok=True)
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR)
    locked = False
    deadline = time.monotonic() + timeout
    try:
        while True:
            try:
                if msvcrt is not None:
                    os.lseek(fd, 0, os.SEEK_SET)
                    msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
                elif fcntl is not None:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                locked = True
                break
            except OSError:
                if time.monotonic() >= deadline:
                    raise TimeoutError("文件锁超时，请稍后重试")
                time.sleep(0.05)
        yield
    finally:
        if locked:
            try:
                if msvcrt is not None:
                    os.lseek(fd, 0, os.SEEK_SET)
                    msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
                elif fcntl is not None:
                    fcntl.flock(fd, fcntl.LOCK_UN)
            except OSError:
                pass
        os.close(fd)


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_NO_REDIRECT_OPENER = urllib.request.build_opener(_NoRedirectHandler())


def format_api_error(status, payload):
    detail = ""
    if isinstance(payload, dict):
        detail = str(payload.get("description") or payload.get("message") or "").strip()
    elif isinstance(payload, str):
        detail = payload.strip()
    detail = re.sub(r"[\r\n]+", " ", detail)
    if len(detail) > 140:
        detail = detail[:139] + "…"

    if status == 0:
        low = detail.lower()
        if "timed out" in low or "timeout" in low:
            return "请求超时"
        if "ssl" in low or "certificate" in low:
            return f"证书校验失败：{detail}" if detail else "证书校验失败"
        if "getaddrinfo" in low or "name or service not known" in low:
            return "无法解析域名"
        return f"连接失败：{detail}" if detail else "请求失败"
    if status == 401:
        return "Token 无效 HTTP 401"
    if status == 405:
        return "不支持写入 HTTP 405"
    if status == 403:
        return "访问被拒绝 HTTP 403"
    if status in (301, 302, 303, 307, 308):
        return detail or f"请求被重定向 HTTP {status}"
    return detail or f"HTTP {status}"


def _api_request_once(method, url, token=None, body=None, timeout=18, raw_body=None, content_type=None):
    cur_method = method.upper()
    cur_url = url
    if raw_body is not None:
        data_bytes = raw_body.encode("utf-8") if isinstance(raw_body, str) else bytes(raw_body)
        req_ctype = content_type
    elif body is not None:
        data_bytes = json.dumps(body, ensure_ascii=False).encode("utf-8")
        req_ctype = content_type or "application/json"
    else:
        data_bytes = None
        req_ctype = content_type

    for _hop in range(4):
        headers = {
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        }
        if token:
            headers["Authorization"] = "Bearer " + token
        if req_ctype:
            headers["Content-Type"] = req_ctype

        req = urllib.request.Request(cur_url, data=data_bytes, headers=headers, method=cur_method)
        try:
            with _NO_REDIRECT_OPENER.open(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", errors="replace")
                if not raw.strip():
                    return resp.status, {}
                try:
                    return resp.status, json.loads(raw)
                except Exception:
                    return resp.status, {"message": raw[:200]}
        except urllib.error.HTTPError as e:
            if e.code in (301, 302, 303, 307, 308):
                loc = e.headers.get("Location") if e.headers else None
                try:
                    e.read()
                except Exception:
                    pass
                if not loc:
                    return e.code, {"message": f"重定向缺少目标地址 (HTTP {e.code})"}
                next_url = urllib.parse.urljoin(cur_url, loc)
                p_cur = urllib.parse.urlparse(cur_url)
                p_next = urllib.parse.urlparse(next_url)
                same_host = (p_cur.hostname or "").lower() == (p_next.hostname or "").lower()
                downgraded = p_cur.scheme.lower() == "https" and p_next.scheme.lower() == "http"
                if token and (not same_host or downgraded):
                    target_host = p_next.netloc or next_url
                    return e.code, {
                        "message": f"目标重定向至 {target_host}，已中止以保护登录凭据；请直接填写最终地址"
                    }
                if cur_method not in ("GET", "HEAD") and not same_host:
                    target_host = p_next.netloc or next_url
                    return e.code, {
                        "message": f"写请求被重定向至其他域名 ({target_host})，请直接填写最终镜像地址"
                    }
                # Preserve PUT/POST method & body for 307/308 or same-host http->https upgrade
                if e.code == 303:
                    cur_method = "GET"
                    data_bytes = None
                    req_ctype = None
                cur_url = next_url
                continue

            raw = e.read().decode("utf-8", errors="replace")
            try:
                payload = json.loads(raw) if raw.strip() else {}
            except Exception:
                payload = {"message": raw[:200]}
            return e.code, payload
        except Exception as e:
            return 0, {"message": str(e)}

    return 308, {"message": "重定向次数过多，请检查镜像站地址"}


def api_request(method, path, token=None, body=None, query=None, base_url=None, timeout=18, retries=0, raw_body=None, content_type=None):
    url = (base_url or API_BASE).rstrip("/") + path
    if query:
        url += "?" + urllib.parse.urlencode(query)

    last_status, last_payload = 0, {"message": "网络请求失败"}
    for attempt in range(max(0, int(retries)) + 1):
        status, payload = _api_request_once(
            method, url, token=token, body=body, timeout=timeout, raw_body=raw_body, content_type=content_type
        )
        last_status, last_payload = status, payload
        retryable = status in (0, 429, 502, 503, 504)
        if not retryable or attempt >= retries:
            return status, payload
        time.sleep(0.6 * (attempt + 1))
    return last_status, last_payload


_CN_SEASON_MAP = {
    "一": 1, "二": 2, "三": 3, "四": 4, "五": 5,
    "六": 6, "七": 7, "八": 8, "九": 9, "十": 10,
}


def extract_season_from_text(text):
    if not text:
        return None
    s = str(text)
    m = re.search(r"第\s*(\d{1,2})\s*[季期部]", s)
    if m:
        return int(m.group(1))
    m = re.search(r"第\s*([一二三四五六七八九十])\s*[季期部]", s)
    if m:
        return _CN_SEASON_MAP.get(m.group(1))
    m = re.search(r"(?:Season\s*|(?:\bS))(\d{1,2})(?=\b|[^0-9A-Za-z]|$)", s, flags=re.I)
    if m:
        return int(m.group(1))
    m = re.search(r"(\d{1,2})\s*(?:nd|rd|th)\s*Season", s, flags=re.I)
    if m:
        return int(m.group(1))
    m = re.search(r"(?:^|\s)(II|III|IV)(?:\s|$)", s)
    if m:
        return {"II": 2, "III": 3, "IV": 4}.get(m.group(1))
    return None


def parse_hint_episode(hint_episode):
    if not hint_episode:
        return None, ""
    raw = str(hint_episode).strip()
    if not raw:
        return None, ""
    m = re.match(r"^第\s*(\d+(?:\.5)?)\s*[话集回話](?:[\s:：\-—–·|]*(.*))?$", raw)
    if m:
        val = float(m.group(1))
        ep_num = int(val) if val.is_integer() else val
        ep_title = (m.group(2) or "").strip()
        return ep_num, ep_title
    m2 = re.match(r"^(?:EP?|#)?\s*(\d{1,3}(?:\.5)?)(?:[\s:：\-—–·|]+(.*))?$", raw, flags=re.I)
    if m2:
        val = float(m2.group(1))
        ep_num = int(val) if val.is_integer() else val
        ep_title = (m2.group(2) or "").strip()
        return ep_num, ep_title
    return None, raw


def parse_file_meta(filepath, hint_anime=""):
    base = os.path.splitext(os.path.basename(filepath))[0]
    folder = os.path.basename(os.path.dirname(filepath))

    # Strip release group tags and technical suffixes for clean matching
    def clean(s):
        s = re.sub(r"^(\[[^\]]*\]|\([^)]*\)|【[^】]*】)\s*", "", s)
        s = re.sub(r"(\[[^\]]*\]|\([^)]*\)|【[^】]*】)", " ", s)
        s = re.sub(r"\b(1080p|2160p|720p|4K|WEB-?DL|BDRip|BluRay|HEVC|H\.?264|H\.?265|x264|x265|AAC[\d.]*|FLAC|CR|AMZN|NF|B-Global|CHT|CHS|GB|BIG5|10bit|8bit)\b.*", "", s, flags=re.I)
        s = re.sub(r"[._]+", " ", s)
        return re.sub(r"\s+", " ", s).strip(" -_")

    season = None
    has_explicit_season = False
    episode = None
    title = ""

    patterns = [
        r"^(?P<t>.+?)[._\s-]+S(?P<s>\d{1,2})[._\s-]*E(?P<e>\d{1,3}(?:\.5)?)(?=[^0-9]|$)",
        r"^(?P<t>.+?)[._\s-]+第\s*(?P<s>\d{1,2})\s*[季部][._\s-]+第?\s*(?P<e>\d{1,3}(?:\.5)?)\s*[话集回]?",
        r"^(?P<t>.+?)[._\s-]+(?:EP?\.?\s*)(?P<e>\d{1,3}(?:\.5)?)(?=[^0-9]|$)",
        r"^(?P<t>.+?)[._\s-]*第\s*(?P<e>\d{1,3}(?:\.5)?)\s*[话集回]",
        r"^(?P<t>.+?)\s*\[(?P<e>\d{1,3}(?:\.5)?)(?:v\d+)?\]",
        r"^(?P<t>.+?)\s*-\s*(?P<e>\d{1,3}(?:\.5)?)(?:\s|$)",
    ]

    for pat in patterns:
        m = re.search(pat, base, flags=re.I)
        if m:
            gd = m.groupdict()
            title = clean(gd.get("t") or "")
            if gd.get("s"):
                season = int(gd["s"])
                has_explicit_season = True
            if gd.get("e"):
                try:
                    episode = float(gd["e"])
                    if episode.is_integer():
                        episode = int(episode)
                except Exception:
                    pass
            break

    if not title:
        title = clean(base)

    # Fallback: trailing space-separated episode number after stripping release/tech tags
    # e.g. "[Beatrice-Raws] Tengen Toppa Gurren Lagann 02 [BDRip 1920x1080 HEVC FLAC]"
    if episode is None and title:
        m_tail = re.match(r"^(?P<t>.+?)\s+(?P<e>\d{1,3}(?:\.5)?)(?:v\d+)?$", title, flags=re.I)
        if m_tail:
            cand_t = m_tail.group("t").strip(" -_")
            cand_e_str = m_tail.group("e")
            clean_folder = clean(folder) if folder else ""
            bad_prefix = bool(re.search(
                r"(?:^|\s)(?:Season|Part|Cour|Vol\.?|Volume|Movie|OVA|OAD|SP|Special|第)$",
                cand_t,
                flags=re.I,
            ))
            # Avoid mistaking numbers that are part of the anime title (e.g. "Mob Psycho 100", "Steins;Gate 0")
            in_folder_title = bool(clean_folder and re.search(rf"(?:^|\s){re.escape(cand_e_str)}$", clean_folder))
            is_single_zero = (cand_e_str == "0")
            is_single_digit = (len(cand_e_str) == 1)
            folder_confirms = bool(clean_folder and clean_folder.lower() == cand_t.lower())
            if (
                len(cand_t) >= 2
                and not bad_prefix
                and not in_folder_title
                and not is_single_zero
                and (not is_single_digit or folder_confirms)
            ):
                try:
                    ev = float(cand_e_str)
                    episode = int(ev) if ev.is_integer() else ev
                    title = cand_t
                except Exception:
                    pass

    if (not title or len(title) < 2) and folder:
        title = clean(folder)

    if season is None:
        inferred = extract_season_from_text(base) or extract_season_from_text(folder)
        if inferred is not None:
            season = inferred
            has_explicit_season = True

    if hint_anime and hint_anime.strip():
        title = hint_anime.strip()
        hint_season = extract_season_from_text(title)
        if hint_season is not None:
            season = hint_season

    return title, season, episode, has_explicit_season


def parse_episode_and_title(filepath, hint_anime=""):
    title, season, episode, _ = parse_file_meta(filepath, hint_anime)
    return title, season, episode


def search_subjects_legacy(keyword, token=None):
    encoded = urllib.parse.quote(keyword, safe="")
    status, data = api_request(
        "GET",
        f"/search/subject/{encoded}",
        token=token,
        query={"type": 2, "responseGroup": "small", "max_results": 12},
    )
    if status == 401 and token:
        status, data = api_request(
            "GET",
            f"/search/subject/{encoded}",
            token=None,
            query={"type": 2, "responseGroup": "small", "max_results": 12},
        )
    if status < 200 or status >= 300:
        msg = data.get("description") or data.get("message") if isinstance(data, dict) else ""
        return None, msg or f"HTTP {status}"
    raw_list = data.get("list") if isinstance(data, dict) else None
    items = []
    for s in raw_list or []:
        if not isinstance(s, dict) or not s.get("id"):
            continue
        eps_val = s.get("eps_count")
        if eps_val is None:
            eps_val = s.get("eps")
        items.append({
            "id": s.get("id"),
            "name": s.get("name") or "",
            "name_cn": s.get("name_cn") or s.get("name") or "",
            "date": s.get("air_date") or "",
            "eps": eps_val,
        })
    return items, None


def search_subjects(keyword, token=None):
    status, data = api_request(
        "POST",
        "/v0/search/subjects",
        token=token,
        body={"keyword": keyword, "filter": {"type": [2]}},
        query={"limit": 12},
    )
    if status == 401 and token:
        status, data = api_request(
            "POST",
            "/v0/search/subjects",
            token=None,
            body={"keyword": keyword, "filter": {"type": [2]}},
            query={"limit": 12},
        )
    if status == 0 or status >= 500 or status == 404:
        legacy_items, legacy_err = search_subjects_legacy(keyword, token=token)
        if legacy_err is None:
            return legacy_items, None
    if status < 200 or status >= 300:
        return None, data.get("description") or data.get("message") or f"HTTP {status}"
    items = []
    for s in data.get("data") or []:
        items.append({
            "id": s.get("id"),
            "name": s.get("name") or "",
            "name_cn": s.get("name_cn") or s.get("name") or "",
            "date": s.get("date") or "",
            "eps": s.get("eps") or s.get("total_episodes") or 0,
        })
    return items, None


def cmd_status(cfg_dir):
    auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
    user = auth.get("user")
    if auth.get("token") and isinstance(user, dict) and user.get("username"):
        out_json({
            "ok": True,
            "logged_in": True,
            "username": user.get("username"),
            "nickname": user.get("nickname") or user.get("username"),
        })
    else:
        out_json({"ok": True, "logged_in": False})


def cmd_login(cfg_dir, token):
    token = (token or "").strip()
    if not token:
        out_json({"ok": False, "error": "Access Token 不能为空"})
        return
    status, user = api_request("GET", "/v0/me", token=token, retries=1)
    if status < 200 or status >= 300 or not isinstance(user, dict) or not user.get("username"):
        out_json({"ok": False, "error": format_api_error(status, user)})
        return
    save_json(os.path.join(cfg_dir, "bangumi-auth.json"), {"token": token, "user": user})
    out_json({
        "ok": True,
        "username": user.get("username"),
        "nickname": user.get("nickname") or user.get("username"),
    })


def cmd_logout(cfg_dir):
    p = os.path.join(cfg_dir, "bangumi-auth.json")
    if os.path.exists(p):
        os.remove(p)
    out_json({"ok": True})


def cmd_search(cfg_dir, keyword):
    auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
    items, err = search_subjects(keyword, auth.get("token"))
    if err:
        out_json({"ok": False, "error": err})
        return
    out_json({"ok": True, "items": items})


def cmd_bind_folder(cfg_dir, folder_key, subject_id, subject_name, ep_num=None, filepath=None):
    mp = os.path.join(cfg_dir, "bangumi-map.json")
    lock_path = os.path.join(cfg_dir, "_cache", "bangumi-map.lock")
    norm_key = os.path.normpath(folder_key).lower()
    try:
        with file_lock(lock_path):
            mapping = load_json(mp, {})
            mapping[norm_key] = {"id": int(subject_id), "name": subject_name}
            save_json(mp, mapping)
    except Exception as e:
        out_json({"ok": False, "error": str(e) or "写入关联映射失败"})
        return

    resolved_ep = None
    resolved_season = None
    has_explicit_season = False
    if ep_num is not None and str(ep_num).strip() != "":
        try:
            fval = float(str(ep_num).strip())
            resolved_ep = int(fval) if fval.is_integer() else fval
        except Exception:
            resolved_ep = None

    if filepath and str(filepath).strip() != "":
        try:
            _, parsed_season, parsed_ep, has_explicit_season = parse_file_meta(filepath, subject_name or "")
            if resolved_ep is None:
                resolved_ep = parsed_ep
            if parsed_season:
                resolved_season = parsed_season
        except Exception:
            pass
    if resolved_season is None and resolved_ep is not None:
        resolved_season = extract_season_from_text(subject_name) or 1

    ep_title = ""
    ep_id = None
    ep_matched = False
    if resolved_ep is not None:
        try:
            auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
            ep_obj, _ = get_episode_info(
                cfg_dir,
                subject_id,
                resolved_ep,
                auth.get("token"),
                allow_cache=True,
                has_explicit_season=has_explicit_season,
            )
            if ep_obj:
                ep_matched = True
                ep_title = extract_ep_title(ep_obj)
                ep_id = ep_obj.get("id")
                ep_in_season = normalize_ep_number(ep_obj.get("ep"))
                if ep_in_season is not None:
                    resolved_ep = ep_in_season
        except Exception:
            ep_title = ""

    out_json({
        "ok": True,
        "episode": resolved_ep,
        "episode_id": ep_id,
        "episode_matched": ep_matched,
        "season": resolved_season,
        "episode_title": ep_title,
    })


def normalize_ep_number(val):
    if val is None:
        return None
    try:
        f = float(val)
        return int(f) if f.is_integer() else f
    except Exception:
        return None


def extract_ep_title(ep_obj):
    if not isinstance(ep_obj, dict):
        return ""
    return (ep_obj.get("name_cn") or ep_obj.get("name") or "").strip()


def find_episode_by_field(episodes, field, target):
    if target is None:
        return None
    try:
        t = float(target)
    except Exception:
        return None
    for ep in episodes or []:
        try:
            v = ep.get(field)
            if v is not None and abs(float(v) - t) < 1e-6:
                return ep
        except Exception:
            continue
    return None


def find_episode_in_list(episodes, target_ep, has_explicit_season=False, hint_ep_num=None, hint_ep_title="", ep_id_hint=None):
    eps = episodes or []
    if not eps:
        return None

    if ep_id_hint is not None:
        try:
            want_id = int(ep_id_hint)
            for ep in eps:
                if ep.get("id") is not None and int(ep["id"]) == want_id:
                    return ep
        except Exception:
            pass

    sorts = []
    for ep in eps:
        try:
            if ep.get("sort") is not None and float(ep["sort"]) > 0:
                sorts.append(float(ep["sort"]))
        except Exception:
            continue
    min_sort = min(sorts) if sorts else 1.0
    max_sort = max(sorts) if sorts else 0.0
    is_continuing_sort = min_sort > 1.0

    # 1. Exact episode subtitle match when danmaku provides a non-empty episode title
    clean_hint_title = (hint_ep_title or "").strip().lower()
    if clean_hint_title:
        for ep in eps:
            n_cn = (ep.get("name_cn") or "").strip().lower()
            n_orig = (ep.get("name") or "").strip().lower()
            if clean_hint_title and (clean_hint_title == n_cn or clean_hint_title == n_orig):
                return ep

    # 2. Check continuing absolute numbering (e.g. [13]-[25] for Season 2 where sort=13..25)
    file_in_sort_range = False
    if target_ep is not None and is_continuing_sort:
        try:
            ft = float(target_ep)
            file_in_sort_range = (min_sort - 1e-6) <= ft <= (max_sort + 1e-6)
        except Exception:
            file_in_sort_range = False

    by_hint_ep = find_episode_by_field(eps, "ep", hint_ep_num) if hint_ep_num is not None else None
    by_file_sort = find_episode_by_field(eps, "sort", target_ep) if target_ep is not None else None

    if by_hint_ep is not None and by_file_sort is not None and by_hint_ep.get("id") == by_file_sort.get("id"):
        return by_hint_ep
    if not has_explicit_season and file_in_sort_range and by_file_sort is not None:
        return by_file_sort
    if by_hint_ep is not None:
        return by_hint_ep

    # 3. Standard lookup: prefer ep field, fallback to sort field
    by_ep = find_episode_by_field(eps, "ep", target_ep)
    if by_ep is not None:
        return by_ep
    return by_file_sort


def fetch_subject_episodes_legacy(subject_id, token=None):
    sid = int(subject_id)
    status, obj = api_request("GET", f"/subject/{sid}/ep", token=token)
    if status == 401 and token:
        status, obj = api_request("GET", f"/subject/{sid}/ep", token=None)
    if status < 200 or status >= 300:
        if status == 0:
            return None, False, "网络请求失败"
        msg = obj.get("description") or obj.get("message") if isinstance(obj, dict) else ""
        return None, False, msg or f"HTTP {status}"
    raw_eps = obj.get("eps") if isinstance(obj, dict) else None
    main_eps = [ep for ep in (raw_eps or []) if isinstance(ep, dict) and ep.get("type") == 0]
    main_eps.sort(key=lambda e: (float(e.get("sort") or 0), int(e.get("id") or 0)))
    all_eps = []
    for idx, ep in enumerate(main_eps, start=1):
        ep_val = ep.get("ep")
        if ep_val is None:
            ep_val = idx
        all_eps.append({
            "id": ep.get("id"),
            "ep": ep_val,
            "sort": ep.get("sort"),
            "name_cn": (ep.get("name_cn") or "").strip(),
            "name": (ep.get("name") or "").strip(),
        })
    return all_eps, True, None


def fetch_subject_episodes(subject_id, token=None):
    sid = int(subject_id)
    all_eps = []
    offset = 0
    complete = False
    for _ in range(50):
        status, obj = api_request(
            "GET",
            "/v0/episodes",
            token=token,
            query={"subject_id": sid, "type": 0, "limit": 100, "offset": offset},
        )
        if status == 401 and token:
            token = None
            status, obj = api_request(
                "GET",
                "/v0/episodes",
                token=None,
                query={"subject_id": sid, "type": 0, "limit": 100, "offset": offset},
            )
        if offset == 0 and (status == 0 or status >= 500 or status == 404):
            legacy_eps, legacy_complete, legacy_err = fetch_subject_episodes_legacy(sid, token=token)
            if legacy_err is None:
                return legacy_eps, legacy_complete, None
        if status < 200 or status >= 300:
            if status == 0:
                return None, False, "网络请求失败"
            msg = obj.get("description") or obj.get("message") or f"HTTP {status}"
            return None, False, msg
        batch = obj.get("data") or []
        for ep in batch:
            all_eps.append({
                "id": ep.get("id"),
                "ep": ep.get("ep"),
                "sort": ep.get("sort"),
                "name_cn": (ep.get("name_cn") or "").strip(),
                "name": (ep.get("name") or "").strip(),
            })
        offset += len(batch)
        total = obj.get("total")
        if not batch or (total is not None and offset >= int(total)):
            complete = True
            break
    return all_eps, complete, None


def get_episode_info(
    cfg_dir,
    subject_id,
    ep_num,
    token=None,
    allow_cache=True,
    has_explicit_season=False,
    hint_ep_num=None,
    hint_ep_title="",
    ep_id_hint=None,
):
    try:
        sid = int(subject_id)
        target_ep = float(ep_num) if ep_num is not None else None
    except Exception:
        return None, "集数格式无效"

    cache_path = os.path.join(cfg_dir, "_cache", "bangumi-episodes-cache.json")
    cache = load_json(cache_path, {})
    sid_key = str(sid)
    now = int(time.time())

    if allow_cache and sid_key in cache and isinstance(cache[sid_key], dict):
        entry = cache[sid_key]
        age = now - int(entry.get("ts") or 0)
        is_complete = bool(entry.get("complete", True))
        found = find_episode_in_list(
            entry.get("episodes"),
            target_ep,
            has_explicit_season=has_explicit_season,
            hint_ep_num=hint_ep_num,
            hint_ep_title=hint_ep_title,
            ep_id_hint=ep_id_hint,
        )
        if found:
            has_title = bool(extract_ep_title(found))
            if (has_title and age < 7 * 86400) or age < 3 * 3600:
                return found, None
        elif is_complete and age < 3 * 3600:
            return None, None

    episodes, complete, err = fetch_subject_episodes(sid, token=token)
    if err is not None:
        # Fallback to stale cache if available when offline
        if sid_key in cache and isinstance(cache[sid_key], dict):
            stale = find_episode_in_list(
                cache[sid_key].get("episodes"),
                target_ep,
                has_explicit_season=has_explicit_season,
                hint_ep_num=hint_ep_num,
                hint_ep_title=hint_ep_title,
                ep_id_hint=ep_id_hint,
            )
            if stale:
                return stale, None
        return None, err

    cache[sid_key] = {"ts": now, "complete": complete, "episodes": episodes}
    if len(cache) > 200:
        ordered = sorted(cache.items(), key=lambda kv: int((kv[1] or {}).get("ts") or 0), reverse=True)
        cache = dict(ordered[:200])
    try:
        save_json(cache_path, cache)
    except Exception:
        pass

    return find_episode_in_list(
        episodes,
        target_ep,
        has_explicit_season=has_explicit_season,
        hint_ep_num=hint_ep_num,
        hint_ep_title=hint_ep_title,
        ep_id_hint=ep_id_hint,
    ), None


def pick_best_subject(items, season):
    cn_nums = {2: "二", 3: "三", 4: "四", 5: "五", 6: "六"}
    sequel_re = re.compile(r"(第\s*[2-9二三四五六七八九]\s*[期季部]|[2-9]\s*期|Season\s*[2-9]|2nd|3rd|4th|\bII\b|\bIII\b)", re.I)
    spinoff_re = re.compile(r"(～|迷你|小剧场|OVA|OAD|剧场版|总集篇|特典|PV|CM|番外|●●)", re.I)

    def score(idx, item):
        text = f"{item.get('name_cn') or ''} {item.get('name') or ''}"
        s = 100 - idx * 3
        raw_eps = item.get("eps")
        if raw_eps is not None:
            try:
                eps = int(raw_eps)
                if eps >= 8:
                    s += 12
                elif eps == 0:
                    s -= 15
            except Exception:
                pass
        if spinoff_re.search(text):
            s -= 35

        if season and season >= 2:
            cn = cn_nums.get(season, str(season))
            pat = re.compile(rf"(第\s*({season}|{cn})\s*[期季部]|{season}\s*期|Season\s*{season})", re.I)
            if pat.search(text):
                s += 55
            elif not sequel_re.search(text):
                s -= 20
        else:
            # Season 1 or unspecified: strongly prefer original season 1 over sequels
            if sequel_re.search(text):
                s -= 45
            else:
                s += 20
        return s

    ranked = sorted(enumerate(items), key=lambda pair: score(pair[0], pair[1]), reverse=True)
    return ranked[0][1]


def cmd_match(cfg_dir, filepath, hint_anime="", hint_episode=""):
    auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
    token = auth.get("token")
    folder_key = os.path.normpath(os.path.dirname(filepath)).lower()
    mapping = load_json(os.path.join(cfg_dir, "bangumi-map.json"), {})

    title, season, episode, has_explicit_season = parse_file_meta(filepath, hint_anime)
    hint_ep_num, hint_ep_title = parse_hint_episode(hint_episode)

    def resolve_ep(sid):
        if not sid or (episode is None and hint_ep_num is None):
            return episode, None, "", False
        try:
            ep_obj, _ = get_episode_info(
                cfg_dir,
                sid,
                episode if episode is not None else hint_ep_num,
                token,
                allow_cache=True,
                has_explicit_season=has_explicit_season,
                hint_ep_num=hint_ep_num,
                hint_ep_title=hint_ep_title,
            )
            if ep_obj:
                resolved = normalize_ep_number(ep_obj.get("ep"))
                if resolved is None:
                    resolved = episode if episode is not None else hint_ep_num
                return resolved, ep_obj.get("id"), extract_ep_title(ep_obj), True
            return episode, None, "", False
        except Exception:
            return episode, None, "", False

    if folder_key in mapping:
        saved = mapping[folder_key]
        sid = saved.get("id")
        res_ep, res_ep_id, res_title, ep_matched = resolve_ep(sid)
        out_json({
            "ok": True,
            "matched": True,
            "source": "folder_cache",
            "subject_id": sid,
            "subject_name": saved.get("name"),
            "season": season or 1,
            "episode": res_ep,
            "episode_id": res_ep_id,
            "episode_matched": ep_matched,
            "episode_title": res_title,
            "query": title,
        })
        return

    if not title:
        out_json({"ok": True, "matched": False, "season": season or 1, "episode": episode, "query": ""})
        return

    query = title
    if season and season > 1 and not re.search(r"第.{1,3}[季部期]|Season\s*\d", query, re.I):
        query_with_season = f"{title} 第{season}季"
    else:
        query_with_season = query

    items, err = search_subjects(query_with_season, token)
    if (err or not items) and query_with_season != query:
        items, err = search_subjects(query, token)

    if err or not items:
        out_json({"ok": True, "matched": False, "season": season or 1, "episode": episode, "query": title, "error": err or ""})
        return

    best = pick_best_subject(items, season)
    sid = best["id"]
    res_ep, res_ep_id, res_title, ep_matched = resolve_ep(sid)
    out_json({
        "ok": True,
        "matched": True,
        "source": "search",
        "subject_id": sid,
        "subject_name": best["name_cn"] or best["name"],
        "season": season or 1,
        "episode": res_ep,
        "episode_id": res_ep_id,
        "episode_matched": ep_matched,
        "episode_title": res_title,
        "query": title,
    })


def cmd_mark(cfg_dir, subject_id, ep_num, ep_id_hint=None):
    auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
    token = (auth.get("token") or "").strip() if isinstance(auth, dict) else ""
    if not token:
        out_json({"ok": False, "error": "请先登录 Bangumi"})
        return

    try:
        sid = int(float(str(subject_id).strip()))
    except Exception:
        out_json({"ok": False, "error": "番剧 ID 无效"})
        return

    ep_id_clean = None
    if ep_id_hint is not None and str(ep_id_hint).strip() != "":
        try:
            ep_f = float(str(ep_id_hint).strip())
            if ep_f > 0 and ep_f.is_integer():
                ep_id_clean = int(ep_f)
        except Exception:
            ep_id_clean = None

    found, err = get_episode_info(cfg_dir, sid, ep_num, token, allow_cache=True, ep_id_hint=ep_id_clean)
    if not found and err is None:
        # Refresh cache once in case new episode was added recently
        found, err = get_episode_info(cfg_dir, sid, ep_num, token, allow_cache=False, ep_id_hint=ep_id_clean)

    if err is not None:
        out_json({"ok": False, "error": f"获取剧集失败：{err}"})
        return
    if not found or not found.get("id"):
        out_json({"ok": False, "error": f"未在 Bangumi 找到第 {ep_num} 话"})
        return

    ep_id = int(found["id"])
    ep_title = extract_ep_title(found)
    user_obj = auth.get("user") if isinstance(auth.get("user"), dict) else {}
    username = str(user_obj.get("username") or "").strip()

    def is_legacy_ok(status, obj):
        if status < 200 or status >= 300:
            return False
        if isinstance(obj, dict) and obj.get("code") is not None:
            try:
                return 200 <= int(obj["code"]) < 300
            except Exception:
                return False
        return True

    def ensure_watching_collection():
        c_status, c_obj = api_request(
            "POST",
            f"/v0/users/-/collections/{sid}",
            token=token,
            body={"type": 3},
            retries=1,
        )
        if c_status >= 500 or c_status == 404:
            # Fallback to official legacy collection update endpoint when v0 write throws 500/502
            l_status, l_obj = api_request(
                "POST",
                f"/collection/{sid}/update",
                token=token,
                raw_body="status=do",
                content_type="application/x-www-form-urlencoded",
                retries=1,
            )
            if is_legacy_ok(l_status, l_obj):
                return 200, l_obj
        return c_status, c_obj

    def mark_episode_v0_or_legacy():
        st, obj = api_request(
            "PUT",
            f"/v0/users/-/collections/-/episodes/{ep_id}",
            token=token,
            body={"type": 2},
            retries=1,
        )
        if st >= 500 or st == 404:
            # Fallback to official legacy episode watched endpoint when v0 write throws 500/502
            l_status, l_obj = api_request(
                "POST",
                f"/ep/{ep_id}/status/watched",
                token=token,
                raw_body=b"",
                retries=1,
            )
            if is_legacy_ok(l_status, l_obj):
                return 200, l_obj
            if isinstance(l_obj, dict) and l_obj.get("code") == 401:
                return 401, l_obj
        return st, obj

    # Ensure subject is in user's collection (3 = watching) if not collected yet
    col_checked_ok = False
    if username:
        encoded_user = urllib.parse.quote(username, safe="")
        col_status, col_obj = api_request(
            "GET",
            f"/v0/users/{encoded_user}/collections/{sid}",
            token=token,
            retries=1,
        )
        if col_status == 401:
            out_json({"ok": False, "error": format_api_error(col_status, col_obj)})
            return
        if col_status == 404:
            post_status, post_obj = ensure_watching_collection()
            if post_status in (401, 403, 405, 301, 302, 307, 308):
                out_json({"ok": False, "error": format_api_error(post_status, post_obj)})
                return
            col_checked_ok = 200 <= post_status < 300
        elif 200 <= col_status < 300:
            col_checked_ok = True

    # Mark episode watched (type=2), with automatic fallback to official legacy endpoint on v0 5xx
    m_status, m_obj = mark_episode_v0_or_legacy()

    # Recovery path: if PUT returns 400 (subject not in collection yet), add collection and retry once
    if m_status == 400:
        err_text = format_api_error(m_status, m_obj).lower()
        if (not col_checked_ok) or ("collection" in err_text) or ("subject" in err_text):
            post_status, post_obj = ensure_watching_collection()
            if 200 <= post_status < 300:
                m_status, m_obj = mark_episode_v0_or_legacy()
            elif post_status in (401, 403, 405):
                out_json({"ok": False, "error": format_api_error(post_status, post_obj)})
                return

    if m_status < 200 or m_status >= 300:
        out_json({"ok": False, "error": format_api_error(m_status, m_obj)})
        return

    out_json({
        "ok": True,
        "episode_id": ep_id,
        "episode_title": ep_title,
        "ep_num": ep_num,
    })


def cmd_test(cfg_dir, target_url=None):
    if target_url is not None and str(target_url).strip() != "":
        base = normalize_api_base(target_url)
        if not base:
            out_json({"ok": False, "error": "地址格式无效"})
            return
    else:
        base = API_BASE

    auth = load_json(os.path.join(cfg_dir, "bangumi-auth.json"), {})
    token = (auth.get("token") or "").strip() if isinstance(auth, dict) else ""

    t0 = time.monotonic()
    status, data = api_request("GET", "/v0/subjects/400602", token=None, base_url=base, timeout=12, retries=0)
    elapsed_ms = max(1, int((time.monotonic() - t0) * 1000))

    if not (200 <= status < 300 and isinstance(data, dict) and data.get("id")):
        if status == 0 or status >= 500 or status == 404:
            t1 = time.monotonic()
            l_status, l_data = api_request("GET", "/subject/400602/ep", token=None, base_url=base, timeout=12, retries=0)
            l_ms = max(1, int((time.monotonic() - t1) * 1000))
            if 200 <= l_status < 300 and isinstance(l_data, dict) and l_data.get("id"):
                out_json({
                    "ok": False,
                    "url": base,
                    "ms": l_ms,
                    "mode": "legacy",
                    "write_ok": False,
                    "error": f"仅只读可用，无法写入同步 · {format_api_error(status, data)}",
                })
                return

        if 200 <= status < 300:
            err_msg = "接口返回异常"
        else:
            err_msg = format_api_error(status, data)
        out_json({"ok": False, "url": base, "ms": elapsed_ms, "error": err_msg})
        return

    # 2. If logged in, verify Authorization forwarding & token validity via /v0/me
    if token:
        me_status, me_data = api_request("GET", "/v0/me", token=token, base_url=base, timeout=12, retries=0)
        if me_status == 401:
            out_json({
                "ok": False,
                "url": base,
                "ms": elapsed_ms,
                "error": "Token 无效 HTTP 401",
            })
            return
        if me_status < 200 or me_status >= 300 or not isinstance(me_data, dict) or not me_data.get("username"):
            out_json({
                "ok": False,
                "url": base,
                "ms": elapsed_ms,
                "error": f"登录验证失败 · {format_api_error(me_status, me_data)}",
            })
            return

    # 3. Zero-mutation write-path probe on non-existent episode_id=0:
    #    - With token: Bangumi validates ID and returns 400 (or 404) -> proves PUT + JSON + Auth work!
    #    - Without token: Bangumi returns 401 JSON -> proves PUT is forwarded rather than blocked (405/403).
    w_status, w_data = api_request(
        "PUT",
        "/v0/users/-/collections/-/episodes/0",
        token=token or None,
        body={"type": 2},
        base_url=base,
        timeout=12,
        retries=0,
    )
    if token:
        write_ok = w_status in (400, 404)
    else:
        write_ok = w_status in (400, 401, 404)

    if not write_ok:
        if w_status == 405:
            w_err = "不支持写入 HTTP 405"
        elif w_status == 401 and token:
            w_err = "写入鉴权失败 HTTP 401"
        elif w_status == 403:
            w_err = "写入被拒绝 HTTP 403"
        else:
            w_err = f"写入异常 · {format_api_error(w_status, w_data)}"
        out_json({
            "ok": False,
            "url": base,
            "ms": elapsed_ms,
            "mode": "v0",
            "write_ok": False,
            "error": w_err,
        })
        return

    out_json({
        "ok": True,
        "url": base,
        "ms": elapsed_ms,
        "mode": "v0",
        "write_ok": True,
        "auth_ok": bool(token),
    })


def main():
    global API_BASE
    if len(sys.argv) < 3:
        out_json({"ok": False, "error": "invalid args"})
        return
    cfg_dir = sys.argv[1]
    cmd = sys.argv[2]
    API_BASE = load_api_base(cfg_dir)

    if cmd == "status":
        cmd_status(cfg_dir)
    elif cmd == "test":
        target = sys.argv[3] if len(sys.argv) >= 4 else None
        cmd_test(cfg_dir, target)
    elif cmd == "login" and len(sys.argv) >= 4:
        cmd_login(cfg_dir, sys.argv[3])
    elif cmd == "logout":
        cmd_logout(cfg_dir)
    elif cmd == "search" and len(sys.argv) >= 4:
        cmd_search(cfg_dir, sys.argv[3])
    elif cmd == "bind" and len(sys.argv) >= 6:
        ep_arg = sys.argv[6] if len(sys.argv) >= 7 else None
        fp_arg = sys.argv[7] if len(sys.argv) >= 8 else None
        cmd_bind_folder(cfg_dir, sys.argv[3], sys.argv[4], sys.argv[5], ep_arg, fp_arg)
    elif cmd == "match" and len(sys.argv) >= 4:
        hint = sys.argv[4] if len(sys.argv) >= 5 else ""
        hint_ep = sys.argv[5] if len(sys.argv) >= 6 else ""
        cmd_match(cfg_dir, sys.argv[3], hint, hint_ep)
    elif cmd == "mark" and len(sys.argv) >= 5:
        ep_id_arg = sys.argv[5] if len(sys.argv) >= 6 else None
        cmd_mark(cfg_dir, sys.argv[3], sys.argv[4], ep_id_arg)
    else:
        out_json({"ok": False, "error": f"unknown command: {cmd}"})


if __name__ == "__main__":
    main()
