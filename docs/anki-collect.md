# 划词收藏到 Anki

在 Easydict 结果窗口标题栏增加一个 **加入 Anki** 按钮，点击即把当前查询结果（单词 + 音标 + 词性释义 + 译文）写入 Anki 生词本。

> Fork of [tisfeng/Easydict](https://github.com/tisfeng/Easydict) @1247790 · GPL-3.0

## 工作方式

划词翻译 → Easydict 弹出结果 → 点标题栏 **加入 Anki**：

- **正面（Front）**：单词本身
- **背面（Back）**：音标 + 逐条「词性. 释义」+ 整段译文（HTML 排版）
- **牌组（Deck）**：设置中可配置，默认 `Easydict`，不存在则自动创建
- **标签**：`easydict`
- **防重**：同一牌组内重复的词不会再次添加
- 成功 / 已存在 / 失败 / Anki 未运行 均有 toast 提示

数据全部取自 Easydict 当前结果（`EZQueryResult`），不额外查词。

## 前置：安装 AnkiConnect

1. 打开 Anki → `工具` → `插件` → `获取插件`
2. 填入代码 **`2055492159`** → 确定 → 重启 Anki
3. 使用时保持 Anki 运行（监听 `127.0.0.1:8765`）

## 设置

`设置 → 通用`：

- **显示「加入 Anki」按钮**：控制标题栏按钮显隐
- **Anki 牌组名称**：卡片写入的目标牌组

## 实现

| 文件 | 改动 |
| --- | --- |
| `Swift/Service/Anki/AnkiService.swift` | 新增：组装卡片 + AnkiConnect 调用（`createDeck` + `addNote`，Alamofire） |
| `objc/.../Titlebar/EZTitlebar.{h,m}` | 标题栏新增 Anki 按钮与点击动作 |
| `objc/.../BaseQueryWindow/EZBaseQueryViewController.{h,m}` | 新增 `addFirstResultToAnki`（仿 `copyFirstTranslatedText`） |
| `Swift/Feature/Configuration/Defaults.Keys+Extension.swift` | 新增 `showAnkiQuickLink`、`ankiDeckName` |
| `Swift/Feature/Configuration/MyConfiguration.swift` | 开关属性 + 显隐刷新 |
| `Swift/View/SettingView/Tabs/TabView/GeneralTab.swift` | 设置项 UI |
| `App/Localizable.xcstrings` | 文案（en / 简 / 繁） |

## 编译

需完整 Xcode（CommandLineTools 不足）：

```bash
xcodebuild build -workspace Easydict.xcworkspace -scheme Easydict
```
