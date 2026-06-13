#!/usr/bin/env node
"use strict";
/*
 * 本地 hvigor wrapper —— 定位“全局安装的 hvigor”并把参数透传给它执行。
 *
 * 设计原因：官方 hvigor-wrapper.js 是 DevEco 按版本生成的样板（约百余行，版本强相关）。
 * 与其手抄易错，不如直接委托到你机器上已装好的全局 hvigor（DevEco「Sync」用的就是它）。
 * DevEco GUI 的 Sync 不走本文件，只读 ../hvigor/hvigor-config.json5；本文件仅供命令行
 * `./hvigorw ...`（scripts/deploy.sh）使用。
 *
 * 覆盖方式：设环境变量 HVIGOR_WRAPPER_JS 指向全局 hvigorw.js 即可跳过自动探测。
 */
const fs = require("fs");
const path = require("path");
const { spawnSync } = require("child_process");

function existsFile(p) {
  try { return p && fs.statSync(p).isFile(); } catch (_) { return false; }
}

// 在某个 .../<name>.org/<name>_<ver>/bin/<bin>.js 结构里挑版本号最大的
function pickVersioned(orgDir, prefix, binRel) {
  if (!fs.existsSync(orgDir)) return null;
  const dirs = fs.readdirSync(orgDir)
    .filter((d) => d.startsWith(prefix + "_"))
    .sort()                 // 字典序，最后一个通常是最新
    .reverse();
  for (const d of dirs) {
    const cand = path.join(orgDir, d, binRel);
    if (existsFile(cand)) return cand;
  }
  return null;
}

function findGlobalHvigor() {
  if (existsFile(process.env.HVIGOR_WRAPPER_JS)) return process.env.HVIGOR_WRAPPER_JS;
  const roots = [
    "/data/app/hvigor.org",                          // HarmonyOS PC 上 DevEco 的安装位置
    path.join(process.env.HOME || "", ".hvigor"),
    path.join(process.env.DEVECO_SDK_HOME || "", "..", "hvigor"),
  ];
  for (const r of roots) {
    const found = pickVersioned(r, "hvigor", path.join("bin", "hvigorw.js"));
    if (found) return found;
  }
  return null;
}

const globalHvigor = findGlobalHvigor();
if (!globalHvigor) {
  console.error("[hvigor-wrapper] 未找到全局 hvigorw.js。");
  console.error("  请设 HVIGOR_WRAPPER_JS=<DevEco>/.../hvigor_<ver>/bin/hvigorw.js 后重试，");
  console.error("  或直接在 DevEco 里点 Sync / Build（GUI 不依赖本脚本）。");
  process.exit(1);
}

const res = spawnSync(process.execPath, [globalHvigor, ...process.argv.slice(2)], {
  stdio: "inherit",
  cwd: path.resolve(__dirname, ".."),
});
process.exit(res.status == null ? 1 : res.status);
