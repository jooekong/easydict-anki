# 划词收藏到 Anki

在 Easydict 结果窗口标题栏加一个 **Anki 收藏按钮**，点一下把当前查的词存进 Anki 生词本。

> Fork of [tisfeng/Easydict](https://github.com/tisfeng/Easydict) · GPL-3.0

## 设计：读、背分离

- **阅读**：用你配置的翻译服务（DeepSeek / GPT 等）看流畅译文
- **收藏**：点 Anki 按钮时，**后台单独用有道词典查一次**，取结构化的音标/词性/释义来建卡——大模型输出是解释性长文，不适合做记忆卡；词典数据才适合背诵

## 卡片形态

牌型 `Easydict 单词`（自建，不依赖你 Anki 的语言/现有牌型），牌组默认 `Easydict`（可配）：

- **正面**：单词 + 音标 + 🔊 点击发音（Anki 内置 TTS）
- **背面**：词性释义 + 近义词
- 自动建牌组/牌型、`allowDuplicate:false` 防重

## 前置：AnkiConnect

1. Anki → 工具 → 插件 → 获取插件 → 代码 `2055492159` → 重启 Anki
2. 用时保持 Anki 运行（监听 `127.0.0.1:8765`）

## 设置（通用）

- **显示「加入 Anki」按钮**
- **Anki 牌组名称**
- 标题栏默认只显示 Anki 按钮；Google / 欧路 / 苹果词典跳转按钮默认关闭，需要可在此开启

## 实现

| 文件 | 作用 |
| --- | --- |
| `Swift/Service/Anki/AnkiService.swift` | 有道查词 + 组装多字段卡片 + AnkiConnect（`createDeck` / `createModel` / `addNote`） |
| `objc/.../Titlebar/EZTitlebar.{h,m}` | 标题栏 Anki 按钮与点击动作 |
| `objc/.../BaseQueryWindow/EZBaseQueryViewController.{h,m}` | `addFirstResultToAnki` |
| `Swift/Feature/Configuration/*` | 显隐开关、牌组名设置、按钮默认精简 |
| `App/Localizable.xcstrings` | 文案（en / 简 / 繁） |

## 构建

需完整 Xcode：

```bash
xcodebuild build -workspace Easydict.xcworkspace -scheme Easydict \
  -configuration Release CODE_SIGNING_ALLOWED=NO
```

产物 `Easydict.app`（`com.izual.Easydict`），可替换官方版日常使用（代价：失去官方自动更新）。
