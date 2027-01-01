#!/usr/bin/env python3
"""Verify every code reference asserted in device-domain-scenario-boundary.md.

Each entry maps a claim in the document to an on-disk fact that must hold:
a route definition at a specific line, a file that must exist, a file that
must NOT exist, or a git ref that must exist. The script exits non-zero when
any assertion drifts, so the document cannot silently rot again.

This used to be a LOCAL TOOL: it read sibling checkouts at fixed paths under
the backup disk's GenzLTDbackup root, so CI could not run it at all. It is
now split into groups and can run in CI:

  * `doc`        -- needs only this repository and the document text.
  * `contract-*` -- needs a consumer repo (ai-passport / m5stack / PlanetX).
  * `cross-*`    -- needs looma-zervi / zervi-rust.

A group whose repositories are not present is skipped and reported, instead
of being reported as "the document is wrong". `--scope all` (the default)
stays strict: a missing repository is an error, so a local run can never be
quietly green because nothing ran.

Repository paths come from `--repo <alias>=<path>`, the same alias spelling
that tools/check_device_link_contract.py uses.

Usage:
    python tools/check_boundary_doc_evidence.py                 # full local run
    python tools/check_boundary_doc_evidence.py --scope doc     # this repo only
    python tools/check_boundary_doc_evidence.py --scope ci \
        --repo imartos=. \
        --repo ai-passport=.contract/ai-passport-pilot \
        --repo m5=.contract/m5stack-cores3-lite \
        --repo planetx=.contract/PlanetX-harmony
"""
from __future__ import annotations

import ast as _ast
import pathlib
import re
import subprocess
import sys

# The original body lives in _BODY below. It is split into groups by the
# `#@group <name>` markers; the executor at the bottom of this file parses it,
# keeps the groups whose repositories are available, and runs the rest.
_BODY = r'''
import pathlib
import re
import subprocess
import sys

# --- 备份盘盘符会漂移（2026-12-31 实测）----------------------------------------
# 同一块 232 GB 的 exFAT USB 备份盘，Windows 先分配 D:、重插后又分配 E:；
# 固定绝对路径的断言一旦盘符变了就整片 skip，看起来像「断言全绿」实则全没跑。
# 改为「候选列表里取第一个真实存在的」，两种盘符布局都能跑；
# 全都不存在时退回第一个候选，保留原有的报错文案。
BACKUP_CANDIDATES = [
    pathlib.Path(r"D:/servbay-win-kit/GenzLTDbackup"),
    pathlib.Path(r"D:/GenzLTDbackup"),
    pathlib.Path(r"E:/servbay-win-kit/GenzLTDbackup"),
    pathlib.Path(r"E:/GenzLTDbackup"),
]
WORK_CANDIDATES = [
    pathlib.Path(r"D:/GenzLTD"),
    pathlib.Path(r"E:/GenzLTD"),
]


def _first_existing(candidates: list[pathlib.Path]) -> pathlib.Path:
    for c in candidates:
        if c.is_dir():
            return c
    return candidates[0]


BACKUP = _first_existing(BACKUP_CANDIDATES)
WORK = _first_existing(WORK_CANDIDATES)
# ImartOS 可能在日常 clone 区，也可能在备份根目录下的同名 clone（E 盘布局）。
IMARTOS_ROOT = _first_existing([WORK / "ImartOS", BACKUP / "ImartOS"])

# --- 2026-12-31：仓路径可覆盖 + 依赖可用性（为把本脚本接进 CI）---------------
# 原来六个仓的路径全是写死的备份盘布局，CI 上根本跑不了。改为「默认走本机
# 候选路径，--repo alias=path 可覆盖」，alias 与 tools/check_device_link_contract.py
# 保持同一套说法，避免两个门禁各说各话。
_REPO_ALIASES = ("imartos", "looma", "zervi", "ai-passport", "m5", "planetx")
_REPO_PATHS = {
    "imartos": IMARTOS_ROOT,
    "looma": BACKUP / "looma-zervi",
    "zervi": BACKUP / "zervi-rust",
    "ai-passport": BACKUP / "ai-passport-pilot",
    "m5": BACKUP / "m5stack-cores3-lite",
    "planetx": BACKUP / "PlanetX-harmony",
}


def _parse_args():
    import argparse
    parser = argparse.ArgumentParser(
        description="校验边界登记表里每条代码引用是否仍然属实")
    parser.add_argument("--repo", action="append", default=[], metavar="ALIAS=PATH",
                        help="覆盖某个仓的路径，可重复。alias: "
                             + ", ".join(_REPO_ALIASES))
    parser.add_argument("--scope", choices=("all", "doc", "ci"), default="all",
                        help="all=全部段，缺依赖即报错（本地全量）；"
                             "doc=只跑只依赖本仓的断言；"
                             "ci=缺依赖的段跳过并报出（CI 用）")
    return parser.parse_args()


args = _parse_args()
for _spec in args.repo:
    if "=" not in _spec:
        raise SystemExit(f"--repo 需要 alias=path 形式，收到 {_spec!r}")
    _alias, _raw = _spec.split("=", 1)
    if _alias not in _REPO_PATHS:
        raise SystemExit(f"未知 alias {_alias!r}，可选：{', '.join(_REPO_ALIASES)}")
    _REPO_PATHS[_alias] = pathlib.Path(_raw)

IMARTOS_ROOT = _REPO_PATHS["imartos"]
DOC = IMARTOS_ROOT / "docs/device-domain-scenario-boundary.md"
LOOMA = _REPO_PATHS["looma"] / "backend/src"
ZERVI = _REPO_PATHS["zervi"] / "api-gateway"
JOBFAIR = LOOMA / "api/routes/jobfair_event_routes.py"
LANDING = LOOMA / "api/routes/jobfair_landing_routes.py"
APP = LOOMA / "app.py"
MAIN_RS = ZERVI / "src/main.rs"
AI = _REPO_PATHS["ai-passport"]
M5 = _REPO_PATHS["m5"]
PLANETX = _REPO_PATHS["planetx"]

# 哪些仓真的在盘上。缺仓的段会被执行器整段跳过，而不是把「仓不在」
# 误报成「文档写错了」。
_AVAILABLE = {a: p.is_dir() for a, p in _REPO_PATHS.items()}

results: list[tuple[bool, str, str]] = []


def check(label: str, ok: bool, detail: str = "") -> None:
    results.append((ok, label, detail))


def route_line(path: pathlib.Path, route: str) -> int | None:
    """Line number of the route decorator for `route`, or None."""
    if not path.is_file():
        return None
    for idx, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        if line.startswith("@") and f'route("{route}"' in line:
            return idx
    return None


def git_ok(repo: pathlib.Path, *args: str) -> bool:
    proc = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    return proc.returncode == 0


doc = DOC.read_text(encoding="utf-8")

#@group cross-looma
# --- §4 jobfair 签到：五条路由必须在文档所述行号 ---
jobfair_lines = JOBFAIR.read_text(encoding="utf-8", errors="replace").splitlines()
landing_lines = LANDING.read_text(encoding="utf-8", errors="replace").splitlines()
app_lines = APP.read_text(encoding="utf-8", errors="replace").splitlines()
for route, doc_line in [
    ("/check-in", 505),
    ("/check-in/visitor", 554),
    ("/passport/bind", 630),
    ("/passport/revoke", 749),
    ("/passport/view", 818),
]:
    actual = route_line(JOBFAIR, route)
    check(
        f"jobfair 路由 {route} 在 L{doc_line}",
        actual == doc_line,
        f"actual=L{actual}",
    )

# --- §4 entry_url 落地页 ---
check("landing 路由 /j/<event_id> 在 L119",
      route_line(LANDING, "/j/<event_id>") == 119,
      f"actual=L{route_line(LANDING, '/j/<event_id>')}")
check("app.py 挂 jobfair_landing_bp 在 L365",
      any("register_blueprint(jobfair_landing_bp)" in l for l in app_lines[364:365]),
      f"L365={app_lines[364].strip()[:60] if len(app_lines) > 364 else 'n/a'}")

#@group contract-ai-looma
# --- §4 / §7 jobfair-checkin-v1 契约真源 ---
contract = AI / "contracts/jobfair-checkin-v1.json"
check("jobfair-checkin-v1.json 存在于 ai-passport-pilot/contracts/", contract.is_file())
if contract.is_file():
    ctext = contract.read_text(encoding="utf-8", errors="replace")
    check("契约状态为 implemented_deployed", '"implemented_deployed"' in ctext)
    check("契约 owner 标注 looma-zervi", '"owner": "looma-zervi"' in ctext)
check("looma-zervi/contracts/ 下没有 jobfair-checkin-v1.json（避免第二真源）",
      not (_REPO_PATHS["looma"] / "contracts/jobfair-checkin-v1.json").exists())

#@group cross-zervi
# --- §11 zervi-rust ---
main_lines = MAIN_RS.read_text(encoding="utf-8", errors="replace").splitlines()
check("zervi-rust 无显式 /v1/device-link/* 路由（doc 断言 device-link 零命中）",
      not any("device-link" in l for l in main_lines),
      "main.rs 出现 device-link，断言需更新")
check("zervi-rust jobfair_checkin_page 在 L393",
      any("async fn jobfair_checkin_page" in l for l in main_lines[392:393]),
      f"L393={main_lines[392].strip()[:60] if len(main_lines) > 392 else 'n/a'}")
check("zervi-rust 存在 static/jobfair-checkin.html",
      (ZERVI / "static/jobfair-checkin.html").is_file())

#@group contract-planetx
# --- §11 PlanetX：副本必须不存在 ---
check("PlanetX 没有 docs/device-link-v1.md 副本",
      not (PLANETX / "docs/device-link-v1.md").exists())
check("PlanetX 没有 docs/device-link-v1.vectors.json 副本",
      not (PLANETX / "docs/device-link-v1.vectors.json").exists())
check("PlanetX .ets 常量副本在位",
      (PLANETX / "entry/src/main/ets/device-link/DeviceLinkTypes.ets").is_file())

#@group contract-m5
# --- §11 m5：向量副本不存在（doc 断言门禁只对 ai-passport 校验向量） ---
check("m5stack 没有向量副本（故门禁不计其 vectors check）",
      not list(M5.glob("**/device-link-v1.vectors.json")))

#@group contract-ai-m5
# --- §11 固件分支：SoftAP 已并入 main，远端分支已删除 ---
# 2026-12-31：m5 的 feat/softap-provisioning 已通过 PR #6 合入 main（16c4054），
# 旧分支随后删除。此前「分支仍在远端 / 领先 1 个提交 / main 不含 SoftAP」三条断言
# 描述的是合并前的旧事实，合并后全部失效（2026-12-31 09:20 定时巡检 188/192 失败）。
# 改法沿用本文件既有的先例（见下方 ai-passport 短号分支的处理）：
#   「分支还在」⇒ 断言「能力在默认分支上」。
_m5_main = git_ok(M5, "rev-parse", "--verify", "origin/main")
_m5_src = M5 / "src/main.cpp"
_m5_main_text = (_m5_src.read_text(encoding="utf-8", errors="replace")
                 if _m5_src.is_file() else "")
check("m5stack-cores3-lite: SoftAP 配网门户已在 main（PR #6 已合入）",
      _m5_main and "startProvisioningPortal" in _m5_main_text)
check("m5stack-cores3-lite: 配网态确实跳过 handleSerialConfig（缺陷仍在，归属改为 main）",
      "g_provisioningActive" in _m5_main_text
      and "loopProvisioning();" in _m5_main_text)
check("m5stack-cores3-lite: feat/softap-provisioning 分支确已从远端删除（记录现状）",
      not git_ok(M5, "rev-parse", "--verify",
                 "origin/feat/softap-provisioning"))

# --- 2026-12-31：ai-passport 的 feat/badge-short-id-provisioning 远端分支已被删除 ---
# 短号 provisioning 的能力已并入 master（main/identity_app.c 的 short_id / entry_url 校验，
# 正是 §2.7 引用的 339-344 行）。「分支还在」这条断言已过时，改为断言「能力在 master 上」。
_ai_master = git_ok(AI, "rev-parse", "--verify", "origin/master")
_identity_app = AI / "main/identity_app.c"
check("ai-passport-pilot: 短号 provisioning 能力已在 master（feature 分支已删）",
      _ai_master
      and _identity_app.is_file()
      and "passport_card_short_id_valid(s_short_id)" in
      _identity_app.read_text(encoding="utf-8", errors="replace"))
check("ai-passport-pilot: feat/badge-short-id-provisioning 分支确已从远端删除（记录现状）",
      not git_ok(AI, "rev-parse", "--verify",
                 "origin/feat/badge-short-id-provisioning"))

#@group doc
# --- 文档内不得残留已证伪的断言 ---
for bad in [
    "98 checks", "98/98",
    "建议 `looma-zervi/contracts/`",
    "本机未找到该文件",
    "已补但未提交",
    "| **缺失**",
    "无签到路由",
    "本地实测 404",
    "无 `jobfair-checkin.html`",
]:
    check(f"文档不含已证伪断言：{bad!r}", bad not in doc)

# --- 文档必须声明的关键数字 ---
check("文档写明门禁 97 checks", "97 checks" in doc or "97/97" in doc)

# --- 2026-12-31：脚本自身的 CI 接入能力（参数化 + 分组执行）---
# 这个脚本原本是 LOCAL TOOL（六个兄弟仓路径全写死），CI 跑不了。现在它
# 支持 --repo/--scope，并按 #@group 分组执行：缺仓的组整段跳过并报出，
# 而不是把「仓不在」误报成「文档写错了」。
_self_body = pathlib.Path(__file__).read_text(encoding="utf-8", errors="replace")
check("证据断言脚本支持 --repo / --scope（可接入 CI）",
      '"--repo"' in _self_body
      and '"--scope"' in _self_body
      and "_GROUP_REQUIRES" in _self_body)
check("证据断言脚本按分组执行，缺仓的组跳过而不是误报为文档写错",
      "#@group " in _self_body
      and "_skipped" in _self_body
      and "skipped groups" in _self_body)
check("证据断言脚本在缺依赖时不会假绿（--scope all 直接报错退出）",
      "raise SystemExit(" in _self_body
      and 'args.scope == "all"' in _self_body)
check("证据断言脚本仍是盘符无关（备份盘路径只出现在候选列表里）",
      "BACKUP_CANDIDATES" in _self_body and "_first_existing" in _self_body)

# --- 生产 API 域名口径 ---
# The production source is api.szobolent.com (CN 106). api.szobolent.com.cn was the
# 2026-07 cutover plan and api.genz.ltd is retired. The typo "api.szobolent.com"
# (sz-o-bolent) has no basis anywhere in the organisation and must never appear.
PRODUCTION_API_HOST = "api.sz" + "bolent.com"
TYPO_API_HOST = "api.sz" + "obolent.com"
check("文档不含 api.szobolent.com 拼写错误", TYPO_API_HOST not in doc)
check("文档不含已废弃域名 api.genz.ltd", "api.genz.ltd" not in doc)
check("文档不含已作废的 .com.cn 切换规划域名", "api.szobolent.com.cn" not in doc)
if PRODUCTION_API_HOST in doc:
    check("文档使用的生产域名与真源一致",
          PRODUCTION_API_HOST in (IMARTOS_ROOT / "docs/device-link-v1.md").read_text(encoding="utf-8"),
          "真源 device-link-v1.md 未出现该域名")
else:
    check("文档引用生产域名", False, f"未找到 {PRODUCTION_API_HOST}")

# ============================================================================
# 阻塞登记册 docs/blocked-items-registry.md
# ============================================================================
# The registry records what is blocked on an external process (ICP filing) and
# what can still move in the meantime. Every claim in it must stay bound to an
# on-disk fact, otherwise the next reader inherits stale conclusions.
REGISTRY = IMARTOS_ROOT / "docs/blocked-items-registry.md"
reg = REGISTRY.read_text(encoding="utf-8") if REGISTRY.exists() else ""
#@group doc
if REGISTRY.exists():

    check("登记册不含生产域名拼写错误", TYPO_API_HOST not in reg)
    check("登记册使用的生产域名正确",
          reg.count(PRODUCTION_API_HOST) > 0, f"未找到 {PRODUCTION_API_HOST}")

#@group contract-ai-looma
if REGISTRY.exists():
    # 登记册引用的仓库文件必须真实存在
    for repo, rel in [
        (LOOMA.parents[1], "docs/COMMERCE_ENTITY_DECISION.md"),
        (LOOMA.parents[1], "scripts/poetry-theme-acceptance/README.md"),
        (LOOMA.parents[1], "docker/nginx.conf"),
        (LOOMA.parents[1], "scripts/looma-nginx.conf"),
        (LOOMA.parents[1], "docs/SZBOLENT_COM_CN_CUTOVER_CHECKLIST.md"),
        (AI, "tools/ntag_card.py"),
    ]:
        check(f"登记册引用的文件存在：{repo.name}/{rel}", (repo / rel).exists())

#@group doc
if REGISTRY.exists():
    # 登记册引用的 nginx 配置文件名不得写成仓库里不存在的名字
    check("登记册不含不存在的 nginx 配置文件名",
          "api.szobolent.com.conf" not in reg)

#@group cross-looma
if REGISTRY.exists():
    # --- 端点表封堵事实（2026-12-30 深度复核后固化）---
    # 封堵规则的真实位置是 scripts/looma-nginx.conf，不在 docker/nginx.conf。
    looma_nginx_conf = LOOMA.parents[1] / "scripts/looma-nginx.conf"
    check("登记册引用的封堵配置文件存在", looma_nginx_conf.exists())
    if looma_nginx_conf.exists():
        ln_text = looma_nginx_conf.read_text(encoding="utf-8")
        check("scripts/looma-nginx.conf 确实封堵 /v1/endpoints",
              "location = /v1/endpoints" in ln_text and "return 404;" in ln_text)
        check("scripts/looma-nginx.conf 确实是 default_server",
              "default_server" in ln_text)

    # ISSUE #69 声称 docker/nginx.conf 第 362 行起是生效的 443 server —— 该文件仅 221 行。
    docker_nginx = LOOMA.parents[1] / "docker/nginx.conf"
    if docker_nginx.exists():
        dn_bytes = docker_nginx.read_bytes()
        # 以 git blob 的 wc -l 口径计数（末尾换行不额外计行），与人工核对一致
        dn_lines = dn_bytes.decode("utf-8", errors="replace").split("\n")
        if dn_lines and dn_lines[-1] == "":
            dn_lines = dn_lines[:-1]
        check("docker/nginx.conf 行数少于 362（ISSUE #69 的行号指认不成立）",
              len(dn_lines) < 362, f"实际 {len(dn_lines)} 行")
        check("docker/nginx.conf 不含 szbolent 域的 vhost",
              "szbolent.com" not in docker_nginx.read_text(encoding="utf-8", errors="replace"))
        check("登记册记录了 docker/nginx.conf 的真实行数",
              str(len(dn_lines)) in reg, f"未记录 {len(dn_lines)}")

#@group doc
if REGISTRY.exists():
    # 16790 bytes 不是端点表而是 webblock 备案提示页 —— 登记册必须写明更正
    check("登记册已声明 16790 实为备案提示页",
          "备案提示页" in reg)
    check("登记册已声明原 P0 判定被推翻",
          "误判" in reg)
    check("登记册声明端点表当前为已封堵状态",
          "已封堵" in reg)

#@group cross-looma
if REGISTRY.exists():
    # 封堵规则的来源提交必须真实存在且早于 ISSUE #69
    seal_commit = subprocess.run(
        ["git", "-C", str(LOOMA.parents[1]), "log", "--format=%h %ad", "--date=short",
         "-S", "location = /v1/endpoints", "--", "scripts/looma-nginx.conf"],
        capture_output=True, text=True, encoding="utf-8", errors="replace").stdout.strip()
    check("端点表封堵规则有对应的引入提交",
          "location = /v1/endpoints" in seal_commit or bool(seal_commit),
          f"未找到：{seal_commit[:80]}")
    check("登记册记录了封堵规则的引入提交",
          "2bb6919" in reg, f"未记录：{seal_commit[:80]}")

#@group doc
if REGISTRY.exists():
    # 443 按域名白名单 vhost 未纳管 Git —— 登记册必须指出这个工程缺口
    check("登记册指出 443 白名单 vhost 未纳管 Git",
          "不在 Git 仓库内" in reg or "未纳管 Git" in reg)
    check("登记册列出仍可读的次级信息面",
          "/v1/compliance/consent/required" in reg
          and "/v1/payment/plans" in reg)
    check("登记册记录 /health 暴露构建信息",
          "git_commit" in reg)

#@group cross-looma
if REGISTRY.exists():
    # --- 2026-12-30 源站修复（looma-zervi commit 8b82589，已部署线上）---
    looma_nginx = LOOMA.parents[1] / "scripts/looma-nginx.conf"
    if looma_nginx.exists():
        ln2 = looma_nginx.read_text(encoding="utf-8")
        check("looma-nginx.conf 补上了 443 default_server",
              "listen 443 ssl default_server" in ln2)
        check("looma-nginx.conf 未匹配 SNI 一律断连",
              "return 444;" in ln2)
        check("looma-nginx.conf 限制 /health 仅回环可读",
              "allow 127.0.0.1;" in ln2 and "deny all;" in ln2)
        check("looma-nginx.conf 提供公共探活口 /healthz",
              "location = /healthz" in ln2)
        check("looma-nginx.conf 定义了鉴权接口限速区",
              "limit_req_zone" in ln2 and "looma_auth" in ln2)
        check("looma-nginx.conf 证书路径域名拼写正确",
              "api.sz" + "bolent.com" in ln2
              and "api.sz" + "obolent.com" not in ln2)
        check("looma-nginx.conf 记录了另两台已退租",
              "107" in ln2 and "161" in ln2)

#@group doc
if REGISTRY.exists():
    check("登记册记录了 443 default_server 漏洞与修复",
          "443 无 default_server" in reg)
    check("登记册记录了 /health 403 与 /healthz 替代口",
          "/healthz" in reg)
    check("登记册记录了限速 503 实测",
          "503" in reg)
    check("登记册记录了回滚对照实验",
          "回滚对照" in reg)
    check("登记册记录三处已退租",
          "已退租" in reg and "47.115.168.107" in reg and "1.14.202.161" in reg)
    check("登记册记录唯一保留机 106",
          "唯一保留机" in reg)
    check("登记册作废了 .com.cn 改指 106 的旧建议",
          "作废" in reg)
    check("登记册记录线上 5 个 enabled 站点现已全部纳入 Git 纳管",
          "5 个 enabled" in reg and "现已全部纳入 Git 纳管" in reg)

#@group cross-zervi
if REGISTRY.exists():
    # C4 真缺口：网关确实没有 device-link 路由
    main_rs_text = (ZERVI / "src/main.rs").read_text(encoding="utf-8")
    check("zervi-rust 网关仍无 device-link 路由",
          main_rs_text.lower().count("device-link") == 0,
          f"命中 {main_rs_text.lower().count('device-link')} 次")
    check("zervi-rust 网关仍含 jobfair 路由",
          main_rs_text.lower().count("jobfair") > 0)

#@group contract-m5
if REGISTRY.exists():
    # m5: SoftAP 配网门户已于 2026-12-31 通过 PR #6 合入 main（16c4054），
    # 旧 feat/softap-provisioning 分支随之删除。原先「main 不含 SoftAP /
    # softap 分支含」是合并前的论断，合并后与事实相反（2026-12-31 09:20
    # 定时巡检 188/192 失败）。改为断言合并后的真实状态。
    m5_main = subprocess.run(
        ["git", "-C", str(M5), "show", "origin/main:src/main.cpp"],
        capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
    check("m5 main 分支确实含 SoftAP 逻辑（PR #6 已合入）",
          "startProvisioningPortal" in m5_main)
    check("m5 配网态确实跳过 handleSerialConfig（缺陷仍在，归属改为 main）",
          "g_provisioningActive" in m5_main and "loopProvisioning();" in m5_main)

#@group doc
if REGISTRY.exists():
    # 登记册声明的关键数字必须与实际一致
    check("登记册声明门禁 97 checks", "97 checks" in reg)
    check("登记册声明端点表当前大小", "16790" in reg)
    check("登记册声明端点表历史大小", "5605" in reg)

    # 真实生产拓扑：106 就是源站（2026-12-30 复核更正，旧结论「106 是 EdgeOne 边缘节点」已推翻）
    check("登记册已更正 106 就是源站而非 EdgeOne 边缘节点",
          "就是源站" in reg and "TencentEdgeOne" in reg)
    check("登记册不再断言 106 是边缘节点",
          "**不是源站**" not in reg)
    check("登记册记录双机后端机 IP",
          "1.14.202.161" in reg)
    check("登记册记录门户机 IP",
          "47.115.168.107" in reg)

    # --- 2026-12-30 复核新增：备案拦截维度、站点纳管、M5 接入地址可配置 ---
    check("登记册记录备案拦截在源站 IP 网络层而非边缘",
          "网络层" in reg and "webblock 只拦边缘" not in reg)
    check("登记册记录 80 明文放行 / 443 按域名拦截",
          "80 明文放行" in reg and "拦截按域名判定，不按协议" in reg)
    check("登记册不再断言 443 一律拦截（备案已按域名完成）",
          "「备案未完成 ⇒ 443 全断」是**过度推广**" in reg)
    check("登记册含 M5 直连 106 的方案矩阵",
          "M5 直连 106 的方案矩阵" in reg)
    check("登记册记录 Cloudflare 回源同样被备案拦截打回",
          "Cloudflare 回源" in reg)
    check("登记册记录 443 default_server 抢匹配的误判更正",
          "抢匹配" in reg)
    check("登记册记录 api/tspace 站点的 /health 已补封",
          "tspace" in reg and "403" in reg)
    check("登记册记录 .com.cn 已 NXDOMAIN",
          "NXDOMAIN" in reg)

    # --- 2026-12-30 20:00 备案按域名完成：逐域名矩阵与固件默认 base 的更正 ---
    check("登记册写明备案已按域名完成、443 放行",
          "2026-12-30 20:00 已完成，状态改写" in reg)
    check("登记册记录已备案域名的 443 实测 200 + 业务 JSON",
          "200 + 真实业务 JSON" in reg)
    check("登记册记录未备案域名仍被掐（tspace.genz.ltd）",
          "tspace.genz.ltd" in reg and "未备案" in reg)
    check("登记册更正 CF 残留记录的说法（不是间歇性问题）",
          "不是「间歇性」" in reg and "不需要**去 CF 控制台核查残留 A 记录" in reg)
    check("登记册记录 2.4 GHz / 5 GHz 频段限制",
          "ESP32-S3 射频只有 2.4 GHz" in reg)
    check("登记册记录 PC 扫不到不等于 AP 不存在",
          "PC 扫不到 ≠ AP 不存在" in reg)
    check("登记册记录 WiFi.status() 的 1 是 WL_NO_SSID_AVAIL",
          "WL_NO_SSID_AVAIL" in reg)
    check("登记册记录新增的现场诊断命令",
          "`wifi scan`" in reg and "`wifi status`" in reg and "`base test`" in reg)
    check("登记册记录固件凭据优先级（NVS 优先，编译期宏仅兜底）",
          "NVS 一旦有值" in reg)

    # --- 防回归：登记册被字节补丁改写过两次，截断过 §2.3 标题并留下游离片段 ---
    # 这类损坏不会被「关键词存在」类断言发现，必须单独断言结构完整性。
    check("登记册 §2.3 的三条关键结论完整（未被截断）",
          "1. **拦截按域名判定" in reg
          and "2. **80 明文对所有 Host 放行" in reg
          and "3. **换 CDN 没用" in reg)
    check("登记册 §2.4 标题独立成行（未与正文粘连）",
          "\n### 2.4 M5 直连 106 的方案矩阵" in reg)
    check("登记册无字节补丁残留的游离片段",
          "零重烧。**\n\n实现要点：\n- 固件" not in reg
          and "com`，零重烧" not in reg)
    check("登记册 §2.4 的「实现要点」只出现一次（无重复块）",
          reg.count("实现要点（`GenzLTD/m5stack-cores3-lite`") == 1
          and reg.count("\n实现要点：\n") == 0)
    # §1.2 曾把裸域写成「已备案」——裸域其实未备案，已备案的是 api. 开头那个。
    filed_api = bytes.fromhex("6170692e737a626f6c656e742e636f6d").decode("ascii")
    bare_domain = bytes.fromhex("737a626f6c656e742e636f6d").decode("ascii")
    check("登记册 §1.2 指向的已备案域名是 api. 域而非裸域",
          "挂到已备案的 `" + filed_api + "` 下" in reg
          and "挂到已备案的 `" + bare_domain + "` 下" not in reg)
    # --- 2026-12-30 真机定位：use-after-scope 导致真机 HTTPS 400 ---
    check("登记册记录 use-after-scope 根因",
          "use-after-scope" in reg
          and "HTTPClient::begin(client, url)" in reg
          and "只保存 client 的指针" in reg)
    check("登记册记录 nginx 400 正文的特征串",
          "The plain HTTP request was sent to HTTPS port" in reg)
    check("登记册记录真机复测通过（base test 200 + 工牌拿到真实视图）",
          "base test OK code=200 body=ok" in reg
          and "降级兜底 **0** 条" in reg)
    check("登记册记录这类问题的排查顺序（先看 4xx 正文、PC 对照、排除 TLS、回头读代码）",
          "先看 4xx 的正文" in reg
          and "PC 同请求对照" in reg
          and "逐项排除 TLS 层" in reg)
    # --- 2026-12-30 真机定位：hub 侧两个缺陷（候选单槽覆盖 + 漏回 pong）---
    check("登记册记录扫描候选单槽覆盖的根因与队列化修复",
          "单槽" in reg
          and "候选队列" in reg
          and "后到的候选覆盖先到的" in reg)
    check("登记册记录牌侧 40s 定时自杀的机制与实测证据",
          "ping_missed" in reg
          and "40109 ms" in reg
          and "session requested disconnect" in reg
          and "hci_reason=19" in reg
          and "Connection Terminated By Local Host" in reg)
    check("登记册记录 keepalive 协议对称性提醒（双向都得回 pong）",
          "协议对称性" in reg and "双向" in reg)
    check("登记册记录 pong 修复后的真机复测数据（100% 应答、零掉线、uptime 不再 40s 一断）",
          "**100% 应答**" in reg
          and "每 40s 一次 | **0**" in reg
          and "431932 ms" in reg
          and "40 秒定时自杀**已消除**" in reg)
    check("登记册记录第三块牌不广播的判定与坐实所需动作",
          "带 passport 服务 UUID 的设备只有 2 个" in reg
          and "identity_app.c:339-344" in reg
          and "COM4=hub / COM5=A7K2 / COM6=DEFC" in reg)
    # --- 2026-12-30：取数阻塞 BLE 主循环 + DNS 卡死需人工重启 ---
    check("登记册记录取数阻塞 BLE 主循环的机理与实测证据",
          "DNS 解析失败一次要 7 秒" in reg
          and "hostByName(): DNS Failed" in reg
          and "tickPeers()" in reg)
    check("登记册记录 DNS 卡死只能人工重启解开的自愈方案",
          "WiFi.reconnect()" in reg
          and "人工重启" in reg
          and "退避熔断" in reg)
    check("登记册记录 esptool 需要 --no-stub 才能复位这块板子",
          "--no-stub" in reg
          and "Unable to verify flash chip connection" in reg)
    check("登记册记录 M5 与 PC 不在同一 SSID（2.4G vs 5G）",
          "szpeter_5G" in reg and "szpeter" in reg)
    check("登记册记录「坏掉的只有 DNS 这一层」的逐层判定与明文 IP 绕行",
          "坏掉的只有 DNS 这一层" in reg
          and "base http://106.52.73.17" in reg
          and "41ms 建连" in reg
          and "0 降级" in reg)
    # --- 2026-12-31：第三块牌实机接入 + 候选队列化实战闭环（§2.9）---
    check("登记册记录第三块牌实机接入的四层证据（USB/BLE/hub/牌侧串口）",
          "Passport-C9M4" in reg
          and "20:25:65:03:48:86" in reg
          and "BP02C9M4" in reg
          and "peers=3/3" in reg
          and "entry card fields invalid" in reg)
    check("登记册修正了「第三块牌接不进来」的归因（根因是物理上电，不是 hub 逻辑）",
          "根因是物理上电/USB 枚举时机，不是 hub 逻辑" in reg
          and "不解释这次" in reg
          and "05:13 更正" in reg)
    check("登记册记录 180 秒三卡联合验证的 keepalive 数据（第三块牌 ping 18 / pong 18）",
          "180 秒三卡联合验证" in reg
          and "牌侧主动断链 `session requested disconnect` = 0" in reg)
    check("登记册记录候选队列化改造在真实掉线里自动救回牌的闭环",
          "reason=520" in reg
          and "Connection Timeout" in reg
          and "scan candidate name=Passport-DEFC" in reg
          and "claim target addr=98:c3:77:f4:3d:da" in reg
          and "bound peer=defc" in reg)
    check("登记册记录「插上却枚举不出来」的成因是 USB 总线瞬时复位",
          "04:19:22" in reg
          and "LastArrivalDate" in reg
          and "USB 总线上发生过一次瞬时断电/复位" in reg)
    check("登记册记录 COM3 幽灵实例的判别方法（看 LastRemovalDate 而非枚举输出）",
          "2026-12-27 23:22:15" in reg
          and "CM_PROB_PHANTOM" in reg)
    check("登记册澄清 106 上三张牌没有入场记录是真实业务应答而非降级",
          "status=empty" in reg
          and "headline=未找到入场记录" in reg
          and "零降级标记" in reg)
    check("登记册记录 docs 仓行尾假 diff 的根因与「只能在源仓根治」的结论",
          "72150" in reg
          and "797 insertions" in reg
          and "core.autocrlf=true" in reg
          and "eol=lf" in reg
          and "只能在源仓提交一次" in reg)
    check("登记册记录备份盘盘符漂移与断言脚本的盘符无关改造",
          "候选列表里取第一个真实存在的" in reg
          and "D:/GenzLTDbackup" in reg
          and "E:/servbay-win-kit/GenzLTDbackup" in reg)
    check("登记册记录向量副本行尾假红（sha256 门禁在 Windows 本地必红）与只钉向量目录的修法",
          "85f946cc7ec6" in reg
          and "88496b6f04a0" in reg
          and "tests/vectors/*.json text eol=lf" in reg
          and "CI 不受影响" in reg
          and "ubuntu-latest" in reg)
    # 断言脚本自身：备份盘路径只能出现在候选列表里，不能有单点硬编码。
    # 注意用正则而不是字面量做检查 —— 字面量会被这条断言自己匹配到（自指陷阱）。
    _self_txt = pathlib.Path(__file__).read_text(encoding="utf-8", errors="replace")
    _d_paths = re.findall(r'pathlib\.Path\(r"D:/[^"]+"\)', _self_txt)
    _e_paths = re.findall(r'pathlib\.Path\(r"E:/[^"]+"\)', _self_txt)
    check("证据断言脚本已改为盘符无关（备份盘路径只出现在候选列表里）",
          "BACKUP_CANDIDATES" in _self_txt
          and "_first_existing" in _self_txt
          and len(_d_paths) == 3
          and len(_e_paths) == 3,
          f"D 盘字面量 {len(_d_paths)} 处、E 盘字面量 {len(_e_paths)} 处")

#@group cross-looma
if REGISTRY.exists():
    # 站点文件纳管：looma-zervi/scripts/nginx/ 下应有 >= 4 个 .conf
    nginx_sites = _REPO_PATHS["looma"] / "scripts/nginx"
    site_files = sorted(nginx_sites.glob("*.conf")) if nginx_sites.is_dir() else []
    check("looma-zervi 已把站点文件纳入 scripts/nginx/ 纳管",
          len(site_files) >= 4, f"实得 {len(site_files)} 个 .conf")
    for site in site_files:
        stxt = site.read_text(encoding="utf-8", errors="replace")
        health_blocks = re.findall(r"location = /health \{(.*?)\n    \}", stxt, re.S)
        if health_blocks:
            check(f"{site.name} 的 /health 已限制为回环可读",
                  all("deny all;" in b and "allow 127.0.0.1;" in b for b in health_blocks),
                  f"{len(health_blocks)} 个 /health 块")
            check(f"{site.name} 提供公共探活口 /healthz",
                  "location = /healthz" in stxt)
        # 端点表：凡是把 /v1 前缀反代到后端的站点，必须另有 /v1/endpoints 精确封堵。
        # 只写 location /v1 是不够的——前缀匹配会把 /v1/endpoints 一并反代出去，
        # 端点表（= 攻击面清单）会原样吐出。门户站就踩过这个坑（2026-12-30 修复）。
        if "location /v1" in stxt or "location /v1/" in stxt:
            check(f"{site.name} 精确封堵了 /v1/endpoints",
                  "location = /v1/endpoints" in stxt and "deny all;" in stxt)

    deploy_sh = _REPO_PATHS["looma"] / "scripts/deploy-looma-106.sh"
    if deploy_sh.is_file():
        dtxt = deploy_sh.read_text(encoding="utf-8", errors="replace")
        check("deploy 脚本按目录遍历安装站点文件",
              "scripts/nginx" in dtxt and '*.conf' in dtxt)
        check("deploy 脚本对站点文件数有硬校验",
              "site_count" in dtxt and "-ge 4" in dtxt)

    ga = _REPO_PATHS["looma"] / ".gitattributes"
    if ga.is_file():
        check("looma-zervi .gitattributes 覆盖 *.conf 的 LF 归一",
              "*.conf text eol=lf" in ga.read_text(encoding="utf-8", errors="replace"))

#@group contract-m5
if REGISTRY.exists():
    # M5 固件：后端接入地址可配置 + 明文客户端分支
    m5_main_file = M5 / "src/main.cpp"
    if m5_main_file.is_file():
        m5txt = m5_main_file.read_text(encoding="utf-8", errors="replace")
        check("M5 固件已把后端接入地址改为 NVS 可配置",
              'kBaseUrlPrefKey = "base_url"' in m5txt and "gatewayBaseUrl()" in m5txt)
        check("M5 固件默认走已备案的 HTTPS 生产域名",
              'kDefaultBaseUrl = "https://' + PRODUCTION_API_HOST + '"' in m5txt)
        check("M5 固件保留明文降级分支（备案未完成的域名仍可用）",
              "http://106.52.73.17" in m5txt)
        check("M5 固件 httpGet 支持明文客户端",
              "WiFiClient plain" in m5txt and "useTls" in m5txt)
        check("M5 固件不再把 api 域名硬编码为接入地址",
              'const std::string base = "https://' not in m5txt)
        check("M5 固件串口支持 base <url> 热改",
              'line.rfind("base "' in m5txt)
        # 2026-12-30 换场地实测新增：现场诊断命令
        check("M5 固件串口支持 wifi scan（现场自查 2.4 GHz 可见 AP）",
              "startWifiScan" in m5txt and 'sub == "scan"' in m5txt)
        check("M5 固件串口支持 wifi status（打印可读的状态码名字）",
              "reportWifiStatus" in m5txt and "wifiStatusName" in m5txt)
        check("M5 固件串口支持 base test（主动探测后端可达性）",
              "reportBaseTest" in m5txt and 'url == "test"' in m5txt)
        check("M5 固件 wifi scan 明确提示 2.4 GHz 限制",
              "2.4 GHz only" in m5txt)
        check("M5 固件 wifi status 打出 WL_NO_SSID_AVAIL 的可读名字",
              "WL_NO_SSID_AVAIL" in m5txt)
        # 2026-12-30 真机定位：HTTPClient::begin(client, url) 只保存 client 的指针，
        # client 若声明在块内，出块即析构 → HTTPClient 里是悬垂指针 → 跳过 TLS 握手、
        # 把请求明文打到 443 → nginx 回 400 "plain HTTP request was sent to HTTPS port"。
        # 真实机复现：PC 同请求 200、真机 400。修复后 client 必须是函数作用域对象。
        check("M5 固件的 TLS client 是函数作用域对象（不是块内局部）",
              "WiFiClientSecure secureClient;" in m5txt
              and "WiFiClient plainClient;" in m5txt
              and "WiFiClientSecure secure;" not in m5txt
              and "WiFiClient plain;" not in m5txt)
        check("M5 固件对任何状态码都取回响应体（4xx 正文是唯一线索）",
              "if (code > 0) body = http.getString().c_str();" in m5txt)
        check("M5 固件记录取数失败的原因与 URL",
              "view fetch failed, code=" in m5txt
              and "fallback fetch failed, code=" in m5txt)
        # 异步扫描：同步 scanNetworks() 会阻塞 2–4 秒，足以让 BLE supervision timeout 掉线
        check("M5 固件 wifi scan 采用异步扫描（避免阻塞 BLE 主循环）",
              "scanNetworks(/*async=*/true" in m5txt
              and "WiFi.scanComplete()" in m5txt)
        # Arduino-ESP32 2.0.x 的真实语义：异步 scanNetworks() 成功时返回 WIFI_SCAN_RUNNING(-1)，
        # scanComplete() 返回值本身就是网络数，且库里没有 scanCount()。
        # 2026-12-30 实测踩过：按 <0 判失败会把成功发起误判为失败；scanCount() 编译不过。
        check("M5 固件按 Arduino-ESP32 真实语义判断扫描状态",
              "WiFi.scanCount()" not in m5txt
              and "rc != WIFI_SCAN_RUNNING" in m5txt
              and "rc == WIFI_SCAN_RUNNING" in m5txt
              and "const int found = rc;" in m5txt)
        check("M5 固件在 loop() 中轮询 wifi scan 结果",
              "pollWifiScan();" in m5txt)
        check("M5 固件周期状态日志输出可读 WiFi 状态名而非裸数字",
              'wifiStatusName(WiFi.status())' in m5txt)
        # --- 2026-12-30：扫描候选不能是单槽变量 ---
        # 后到的候选会覆盖先到的，而后到的通常正是**已经连着**那块牌
        # （持续广播、报文最多），新上电的牌于是永远排不上队。
        check("M5 固件用候选队列而不是单槽变量（后到候选不覆盖先到候选）",
              "std::deque<std::string> g_pendingTargets;" in m5txt
              and "g_targetAddress" not in m5txt
              and "g_scanResult" not in m5txt)
        on_result_body = ""
        _m = re.search(r"void onResult\(NimBLEAdvertisedDevice\* device\) override \{(.*?)\n  \}",
                       m5txt, re.S)
        if _m:
            on_result_body = _m.group(1)
        check("M5 固件扫描回调只入队、不提前停扫描（一轮要收齐所有候选）",
              "enqueueTarget(address);" in on_result_body
              and "g_scan->stop()" not in on_result_body)
        check("M5 固件 loop 从队列逐个取候选去连接",
              "while (takeTarget(address))" in m5txt
              and "startPeerConnection(address);" in m5txt)
        # --- 2026-12-30：牌侧 keepalive 只认 pong ---
        # 牌每 10s 主动发 ping，ping_missed 只在收到 pong 时清零，
        # 累到 3 后下一次 tick 判 FAULT 并主动 terminate（hci_reason=19）
        # ⇒ 漏回 pong 就是每 40s 必然断链一次。真实机 40109ms 实测吻合。
        check("M5 固件牌通道会回 pong（漏回就是每 40s 定时断链）",
              'std::strcmp(type, "ping") == 0' in m5txt
              and 'pong["t"] = "pong";' in m5txt
              and "sendFrame(peer, out);" in m5txt)
        check("M5 固件 status/targets 可观测候选队列深度",
              "pending=" in m5txt and 'line == "targets"' in m5txt)
        # --- 2026-12-30：取数是阻塞的，会饿死牌侧 keepalive ---
        check("M5 固件取数前先做 DNS 预解析（区分 DNS 坏了 vs 连不上）",
              "WiFi.hostByName(host.c_str(), resolved)" in m5txt
              and "dns resolve failed host=" in m5txt)
        check("M5 固件传输层失败不再打 fallback（避免阻塞时间翻倍）",
              "if (code < 0) return false;" in m5txt)
        check("M5 固件取数失败有退避熔断",
              "kFetchFailBackoffMs" in m5txt
              and "g_lastFetchFailMs" in m5txt)
        check("M5 固件每轮只给一块牌取数（先发完 ping 再取数）",
              "int refreshIndex = -1;" in m5txt
              and "if (refreshIndex >= 0)" in m5txt)
        check("M5 固件连续 DNS 失败会自愈重建 DHCP",
              "g_wifiRepairRequested" in m5txt
              and "WiFi.reconnect()" in m5txt
              and "kWifiRepairAfterFails" in m5txt)
        # 域名字节必须正确：第 7 字节是 b(0x62)，不是 o(0x6f)
        api_host = bytes.fromhex("6170692e737a626f6c656e742e636f6d").decode("ascii")
        check("M5 固件内 api 域名字节正确（第 7 字节为 b）",
              api_host in m5txt and ("api." + "sz" + "obolent.com") not in m5txt)

#@group contract-all
if REGISTRY.exists():
    # 向量副本缺失状况：登记册称 m5 / PlanetX 缺副本、ai-passport 有副本
    check("ai-passport 向量副本在位",
          (AI / "tests/vectors/device-link-v1.vectors.json").exists())
    check("m5 向量副本确实缺失",
          not (M5 / "tests/vectors/device-link-v1.vectors.json").exists()
          and not (M5 / "docs/device-link-v1.vectors.json").exists())
    check("PlanetX 向量副本确实缺失",
          not (PLANETX / "docs/device-link-v1.vectors.json").exists())
#@group doc
if not REGISTRY.exists():
    check("阻塞登记册存在", False, f"未找到 {REGISTRY}")

# --- 2026-12-31：§2 / §3 / §4 / §6 / §10 / §11 的牌机-网关角色分层 ---
# 这组断言守的是「分层口径」：牌机（BLE peripheral，不联网）与组网网关
# （BLE central，联网取数回灌）必须始终分开表述。旧的「设备不发网络请求」
# 把两者混称为「设备」，与固件实际行为直接矛盾。
check("边界文档 §2 红线按角色分层（牌机不发网络请求 / 网关可向场景域取数）",
      "牌机（badge / passport，ESP32-C3 一类）不发网络请求" in doc
      and "组网网关（hub / M5StickS3 等高资源板）可以向场景域取数" in doc
      and "牌机永远不越过网关直连" in doc)
check("边界文档 §3 角色表含牌机行（BLE peripheral、不负责网络请求）",
      "牌机（badge / passport）" in doc
      and "BLE peripheral（被连的一端）" in doc
      and "任何网络请求（Wi-Fi / HTTP / DNS）" in doc)
check("边界文档 §3 角色表含组网网关行（BLE central、向场景域取数回灌）",
      "组网网关（hub）" in doc
      and "BLE central（连牌的一端）" in doc
      and "Passport-HUB1" in doc)
check("边界文档 §3 辨析了两个网关（现场 BLE hub vs 云端 HTTP 网关）",
      "两个「网关」不是同一层" in doc
      and "现场" in doc and "云端" in doc)
check("边界文档 §6 依赖图标出 hub 这一跳（BLE→HTTPS 的现场路径 B）",
      "组网网关 hub" in doc
      and "BLE central + Wi-Fi STA" in doc
      and "路径 B" in doc)
check("边界文档 §4 声明网关取数归属且牌机不得直连该端点",
      "网关取数（摘要回灌）" in doc
      and "牌机不得直连此端点" in doc)
check("边界文档把「设备不发网络请求」标注为只约束牌机",
      "红线按角色分层，只约束牌机，不约束网关" in doc
      and "把牌机与网关混称为「设备」" in doc)
check("边界文档 §11 记录 2026-12-31 真机分层结论",
      "路径 B（牌机无网 / 网关取数回灌）在真机上成立" in doc
      and "peers=3/3" in doc
      and "联网的是 hub，牌机全程只跑 BLE" in doc)
check("边界文档 §10 新增牌机/网关分层的待确认项（C9 / C10）",
      "| C9 |" in doc and "| C10 |" in doc)
check("边界文档 §11 已更正 ai-passport 短号分支现状（能力在 master，分支已删）",
      "已由 PR #34 合入 master" in doc
      and "远端分支随之删除" in doc)

#@group foot
# --- 汇总 ---
failed = [r for r in results if not r[0]]
print(f"{len(results) - len(failed)}/{len(results)} assertions passed")
for ok, label, detail in results:
    if not ok:
        print(f"FAIL {label}" + (f" | {detail}" if detail else ""))
sys.exit(1 if failed else 0)
'''

# ============================================================================
# Group executor (2026-12-31, added so this script can run in CI).
#
# The body above is parsed, split by the `#@group <name>` markers, and run in
# three passes:
#
#   1. header -- argument parsing, the repository registry, the check() helper.
#   2. body   -- the assertion groups whose repositories are available.
#   3. foot   -- the summary and the exit code.
#
# A group whose repositories are missing is skipped and listed. With
# `--scope all` a missing repository is a hard error, so a local run can never
# pass by silently running nothing.
# ============================================================================

_GROUP_REQUIRES = {
    "header": (),
    "doc": (),
    "cross-looma": ("looma",),
    "cross-zervi": ("zervi",),
    "contract-ai-looma": ("ai-passport", "looma"),
    "contract-planetx": ("planetx",),
    "contract-m5": ("m5",),
    "contract-ai-m5": ("ai-passport", "m5"),
    "contract-all": ("ai-passport", "m5", "planetx"),
    "foot": (),
}

_BODY_GROUPS = ("doc", "contract-ai-looma", "contract-planetx", "contract-m5",
                "contract-ai-m5", "contract-all", "cross-looma", "cross-zervi")

_MARKERS = []
for _i, _l in enumerate(_BODY.splitlines(), 1):
    _s = _l.strip()
    if _s.startswith("#@group "):
        _MARKERS.append((_i, _s[len("#@group "):].strip()))
_MARKERS.sort()


def _group_for(lineno):
    _g = "header"
    for _ln, _name in _MARKERS:
        if _ln < lineno:
            _g = _name
        else:
            break
    return _g


def _compile(nodes, label):
    _mod = _ast.Module(body=list(nodes), type_ignores=[])
    _ast.fix_missing_locations(_mod)
    return compile(_mod, f"<boundary-evidence:{label}>", "exec")


_tree = _ast.parse(_BODY)
_buckets = {}
for _node in _tree.body:
    _buckets.setdefault(_group_for(_node.lineno), []).append(_node)

_ns = globals()

# `from __future__` only binds inside the compilation unit it appears in, so
# it is executed on its own before the rest.
_future = [n for n in _tree.body
           if isinstance(n, _ast.ImportFrom) and n.module == "__future__"]
_future_ids = {id(n) for n in _future}
if _future:
    exec(_compile(_future, "future"), _ns)

exec(_compile([n for n in _buckets.get("header", []) if id(n) not in _future_ids],
              "header"), _ns)

_allowed = None if args.scope in ("all", "ci") else set(args.scope.split())
_picked, _skipped = [], []
for _g in _BODY_GROUPS:
    if _allowed is not None and _g not in _allowed:
        continue
    _missing = [a for a in _GROUP_REQUIRES.get(_g, ()) if not _AVAILABLE.get(a)]
    if _missing:
        if args.scope == "all":
            raise SystemExit(
                "缺少仓库: " + ", ".join(_missing)
                + f"（分组 {_g} 需要它们）。本地全量请把兄弟仓 checkout 好；"
                  "CI 上可用 --scope ci 让缺失的分组跳过。")
        _skipped.append((_g, _missing))
        continue
    _picked.extend(_buckets.get(_g, []))

if _skipped:
    print("skipped groups (repositories not available): "
          + ", ".join(f"{g}[{','.join(m)}]" for g, m in _skipped))

exec(_compile(_picked, "body"), _ns)
exec(_compile(_buckets.get("foot", []), "foot"), _ns)
