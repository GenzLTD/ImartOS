#!/usr/bin/env python3
"""Verify every code reference asserted in device-domain-scenario-boundary.md.

Each entry maps a claim in the document to an on-disk fact that must hold:
a route definition at a specific line, a file that must exist, a file that
must NOT exist, or a git ref that must exist. The script exits non-zero when
any assertion drifts, so the document cannot silently rot again.

LOCAL TOOL, NOT A CI GATE. It reads sibling checkouts at fixed absolute paths
(the D:/GenzLTDbackup backup disk), so it only runs on a machine that has that
layout. The cross-repo contract gate that CI does run is
tools/check_device_link_contract.py; this one guards the prose of the
boundary registry, which CI cannot check without the sibling repositories.

Usage:
    python tools/check_boundary_doc_evidence.py
"""
from __future__ import annotations

import pathlib
import re
import subprocess
import sys

DOC = pathlib.Path(r"D:/GenzLTD/ImartOS/docs/device-domain-scenario-boundary.md")
IMARTOS_ROOT = pathlib.Path(r"D:/GenzLTD/ImartOS")
LOOMA = pathlib.Path(r"D:/GenzLTDbackup/looma-zervi/backend/src")
ZERVI = pathlib.Path(r"D:/GenzLTDbackup/zervi-rust/api-gateway")
JOBFAIR = LOOMA / "api/routes/jobfair_event_routes.py"
LANDING = LOOMA / "api/routes/jobfair_landing_routes.py"
APP = LOOMA / "app.py"
MAIN_RS = ZERVI / "src/main.rs"
AI = pathlib.Path(r"D:/GenzLTDbackup/ai-passport-pilot")
M5 = pathlib.Path(r"D:/GenzLTDbackup/m5stack-cores3-lite")
PLANETX = pathlib.Path(r"D:/GenzLTDbackup/PlanetX-harmony")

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
jobfair_lines = JOBFAIR.read_text(encoding="utf-8", errors="replace").splitlines()
landing_lines = LANDING.read_text(encoding="utf-8", errors="replace").splitlines()
app_lines = APP.read_text(encoding="utf-8", errors="replace").splitlines()
main_lines = MAIN_RS.read_text(encoding="utf-8", errors="replace").splitlines()

# --- §4 jobfair 签到：五条路由必须在文档所述行号 ---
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

# --- §4 / §7 jobfair-checkin-v1 契约真源 ---
contract = AI / "contracts/jobfair-checkin-v1.json"
check("jobfair-checkin-v1.json 存在于 ai-passport-pilot/contracts/", contract.is_file())
if contract.is_file():
    ctext = contract.read_text(encoding="utf-8", errors="replace")
    check("契约状态为 implemented_deployed", '"implemented_deployed"' in ctext)
    check("契约 owner 标注 looma-zervi", '"owner": "looma-zervi"' in ctext)
check("looma-zervi/contracts/ 下没有 jobfair-checkin-v1.json（避免第二真源）",
      not (pathlib.Path(r"D:/GenzLTDbackup/looma-zervi/contracts/jobfair-checkin-v1.json")).exists())

# --- §11 zervi-rust ---
check("zervi-rust 无显式 /v1/device-link/* 路由（doc 断言 device-link 零命中）",
      not any("device-link" in l for l in main_lines),
      "main.rs 出现 device-link，断言需更新")
check("zervi-rust jobfair_checkin_page 在 L393",
      any("async fn jobfair_checkin_page" in l for l in main_lines[392:393]),
      f"L393={main_lines[392].strip()[:60] if len(main_lines) > 392 else 'n/a'}")
check("zervi-rust 存在 static/jobfair-checkin.html",
      (ZERVI / "static/jobfair-checkin.html").is_file())

# --- §11 PlanetX：副本必须不存在 ---
check("PlanetX 没有 docs/device-link-v1.md 副本",
      not (PLANETX / "docs/device-link-v1.md").exists())
check("PlanetX 没有 docs/device-link-v1.vectors.json 副本",
      not (PLANETX / "docs/device-link-v1.vectors.json").exists())
check("PlanetX .ets 常量副本在位",
      (PLANETX / "entry/src/main/ets/device-link/DeviceLinkTypes.ets").is_file())

# --- §11 m5：向量副本不存在（doc 断言门禁只对 ai-passport 校验向量） ---
check("m5stack 没有向量副本（故门禁不计其 vectors check）",
      not list(M5.glob("**/device-link-v1.vectors.json")))

# --- §11 固件分支：仍存在且领先 ---
for repo, branch, expect_ahead in [
    (AI, "feat/badge-short-id-provisioning", "1"),
    (M5, "feat/softap-provisioning", "1"),
]:
    ref = f"origin/{branch}"
    exists = git_ok(repo, "rev-parse", "--verify", ref)
    check(f"{repo.name}: {branch} 分支仍在远端", exists)
    if exists:
        ahead = subprocess.run(
            ["git", "-C", str(repo), "rev-list", "--count",
             f"origin/{'master' if repo == AI else 'main'}..{ref}"],
            capture_output=True, text=True, encoding="utf-8", errors="replace").stdout.strip()
        check(f"{repo.name}: {branch} 领先 {expect_ahead} 提交", ahead == expect_ahead, f"ahead={ahead}")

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
if REGISTRY.exists():
    reg = REGISTRY.read_text(encoding="utf-8")

    check("登记册不含生产域名拼写错误", TYPO_API_HOST not in reg)
    check("登记册使用的生产域名正确",
          reg.count(PRODUCTION_API_HOST) > 0, f"未找到 {PRODUCTION_API_HOST}")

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

    # 登记册引用的 nginx 配置文件名不得写成仓库里不存在的名字
    check("登记册不含不存在的 nginx 配置文件名",
          "api.szobolent.com.conf" not in reg)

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

    # 16790 bytes 不是端点表而是 webblock 备案提示页 —— 登记册必须写明更正
    check("登记册已声明 16790 实为备案提示页",
          "备案提示页" in reg)
    check("登记册已声明原 P0 判定被推翻",
          "误判" in reg)
    check("登记册声明端点表当前为已封堵状态",
          "已封堵" in reg)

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

    # 443 按域名白名单 vhost 未纳管 Git —— 登记册必须指出这个工程缺口
    check("登记册指出 443 白名单 vhost 未纳管 Git",
          "不在 Git 仓库内" in reg or "未纳管 Git" in reg)
    check("登记册列出仍可读的次级信息面",
          "/v1/compliance/consent/required" in reg
          and "/v1/payment/plans" in reg)
    check("登记册记录 /health 暴露构建信息",
          "git_commit" in reg)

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
    check("登记册记录线上仅 1 个站点在 Git 纳管",
          "5 个 enabled" in reg)

    # C4 真缺口：网关确实没有 device-link 路由
    main_rs_text = (ZERVI / "src/main.rs").read_text(encoding="utf-8")
    check("zervi-rust 网关仍无 device-link 路由",
          main_rs_text.lower().count("device-link") == 0,
          f"命中 {main_rs_text.lower().count('device-link')} 次")
    check("zervi-rust 网关仍含 jobfair 路由",
          main_rs_text.lower().count("jobfair") > 0)

    # m5: main 分支不含 SoftAP，只有 softap 分支含 —— 登记册的核心论断
    m5_main = subprocess.run(
        ["git", "-C", str(M5), "show", "origin/main:src/main.cpp"],
        capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
    m5_softap = subprocess.run(
        ["git", "-C", str(M5), "show", "origin/feat/softap-provisioning:src/main.cpp"],
        capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
    check("m5 main 分支确实不含 SoftAP 逻辑",
          "startProvisioningPortal" not in m5_main)
    check("m5 softap 分支确实含 SoftAP 逻辑",
          "startProvisioningPortal" in m5_softap)
    check("m5 softap 固件配网态跳过 handleSerialConfig（登记册的缺陷论断）",
          "g_provisioningActive" in m5_softap and "handleSerialConfig();" in m5_softap)

    # 登记册声明的关键数字必须与实际一致
    check("登记册声明门禁 97 checks", "97 checks" in reg)
    check("登记册声明端点表当前大小", "16790" in reg)
    check("登记册声明端点表历史大小", "5605" in reg)

    # 真实生产拓扑：106 是 EdgeOne 边缘节点而非源站，双机才是生产架构
    check("登记册声明 106 是 EdgeOne 边缘节点",
          "TencentEdgeOne" in reg)
    check("登记册记录双机后端机 IP",
          "1.14.202.161" in reg)
    check("登记册记录门户机 IP",
          "47.115.168.107" in reg)

    # 向量副本缺失状况：登记册称 m5 / PlanetX 缺副本、ai-passport 有副本
    check("ai-passport 向量副本在位",
          (AI / "tests/vectors/device-link-v1.vectors.json").exists())
    check("m5 向量副本确实缺失",
          not (M5 / "tests/vectors/device-link-v1.vectors.json").exists()
          and not (M5 / "docs/device-link-v1.vectors.json").exists())
    check("PlanetX 向量副本确实缺失",
          not (PLANETX / "docs/device-link-v1.vectors.json").exists())
else:
    check("阻塞登记册存在", False, f"未找到 {REGISTRY}")

# --- 汇总 ---
failed = [r for r in results if not r[0]]
print(f"{len(results) - len(failed)}/{len(results)} assertions passed")
for ok, label, detail in results:
    if not ok:
        print(f"FAIL {label}" + (f" | {detail}" if detail else ""))
sys.exit(1 if failed else 0)
