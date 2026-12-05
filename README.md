# Saber（个人修改版）

一款面向 Android 平板学习的开源手写笔记应用修改版，重点增强中文 PDF 导入显示、手写防误触、离线错题归档与可选自带 API Key（BYOK）多模态解析。

## 主要功能

- **微信分享 PDF 与中文完整显示**：修复 Android `content://` 分享导入流程，接入系统 CJK 字体回退与 `PdfDocumentMissingFontsEvent` 子集前缀字体（如 `AAAAAA+SimSun`）动态映射。
- **手写与橡皮擦优化**：
  - 笔刷栏新增**笔迹手感调节**（防抖流线 / 平滑度 / 压感粗细变化滑块 + 4 组预设 + 实时笔迹预览）；
  - 低缩放（`< 0.9`）已完成笔画平滑显示，同时保留橡皮擦精确几何判定；
  - 双指缩放防误画、防误擦自动回滚；
  - 宽笔画与矩形轮廓橡皮擦修复及重绘优化；
  - 新增“习题演算”“错题复盘”宽行距纸张模板。
- **离线错题本 + 二刷复习 + 可选 BYOK 多模态 AI**：
  - 全屏暗色框选器：暗色遮罩、三分辅助线、四角拖拽微调与框内平移；
  - 平板双栏错题整理工作台：支持**追加到同一本错题集**（如 `/错题本/数学错题集`）或新建独立笔记，原题页与解析页自动分页防剧透；
  - 首页 **✨** 新增**复习错题本（二刷模式）**：按掌握状态（`待重做 / 再练一次 / 已掌握`）和学科筛选，解析默认防剧透遮罩，点一下展开公式排版；
  - 支持首页按文件最后修改日期批量汇总多本笔记，以及可选自带 API Key（通义千问 VL / Gemini / OpenAI / DeepSeek 等兼容接口）流式识图解析。
- **轻量与兼容性**：仅保留 ARM64 精简构建（约 59 MB），全部 13 个原生 `.so` 均满足 Android 16 KB 页对齐要求。

## 下载与安装

- 在本仓库 [Releases](../../releases) 页面下载最新正式签名 APK（`Saber-1.38.0-1530000-arm64-release.apk`）。
- 独立包名 `org.saberstudent.notes`，可与官方版 Saber 共存，互不覆盖。
- 若从早期测试签名包升级，请先在旧版导出备份笔记，卸载后再安装正式签名版。

## 构建与签名

- 自动化测试：`.github/workflows/student-focus-validation.yml`
- 私有正式签名构建：`.github/workflows/student-public-release.yml`（通过 GitHub Actions Secrets 注入私有发布密钥，避免私钥入库）

## 来源与开源许可（GPL-3.0）

本项目基于上游开源项目 **Saber v1.38.0**（原作者：Adil Hanney 及贡献者，原仓库：<https://github.com/saber-notes/saber>）修改构建，**非官方发布版本**。

- 完整修改记录与修改日期见 [MODIFICATIONS.md](MODIFICATIONS.md)。
- 本项目继续遵循 **GNU General Public License v3.0** 开源协议，完整协议文本见 [LICENSE.md](LICENSE.md)。
