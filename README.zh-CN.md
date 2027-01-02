<div align="center">

<a href="https://shivarajbadu.github.io/codelurk/"><img src="docs/images/banner.webp" alt="CodeLurk，不能编辑的代码编辑器。AI 写代码，你潜水。文字旁边，一只大眼毛怪凑过来招手"></a>

# CodeLurk

[English](README.md) · 简体中文 · [日本語](README.ja.md)

CodeLurk 是一款免费开源的 **Mac 代码查看器和 git diff 查看器**，专门用来看 AI 写的代码。<br>
Claude Code、Codex、Cursor 等 AI 编程工具改了什么，它们边改，你边看。

<a href="#install"><img src="docs/images/download.webp" height="52" alt="下载 Mac 版 CodeLurk"></a>

<sub>macOS 13 或更高版本 · Apple 芯片和 Intel · 3.1 MB · 不用注册 · 没有遥测</sub>

[官网（内有毛怪）](https://shivarajbadu.github.io/codelurk/) · [在浏览器里试玩](https://shivarajbadu.github.io/codelurk/#what) · [安装](#install) · [完整版 README](README.md)<br>
<sub>应用、网站和完整版 README 都是英文的。反正代码也是。</sub>

</div>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/changes-dark.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/film-dark.webp">
  <img src="docs/images/film-light.webp" alt="Mac 上的 CodeLurk，AI agent 正在改三个文件，新增的行是绿色，删掉的行是红色。看代码的人选中有问题的一行，写下哪里不对，按回车发给 Claude Code，看着它改好，再用 ⌘K 把文件一个个标为已读">
</picture>

```sh
curl -fsSL https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh | sh
```
<sub>“终端”里一行命令搞定，不用输密码。不放心就[先看看脚本](install.sh)，连不上就[手动安装](#install)。</sub>

## 看代码，用不着编辑器
现在代码大多是 agent 写的，但总得有人看。这个人就是你。可光是为了看代码，大多数人就开着一整个编辑器：调试器、插件市场，外加四十个插件。

```text
VS Code   940 MB  █████████████████████
CodeLurk    7 MB  ▏
```
<sub>磁盘占用：VS Code 1.151，CodeLurk 0.4.0，Apple 芯片的 Mac。</sub>

把编辑功能拿掉，剩下的就是 CodeLurk，一个不能编辑的代码编辑器。AI 写代码，你潜水（lurk 就是潜水的意思）。它故意长得像 VS Code，省得你重新学。不过它是原生 Mac 应用，不是网页套壳：没有插件要更新，“活动监视器”里也没有 `Code Helper (Renderer)`。

- **它记得你看过什么**。Git 知道你提交过什么，不知道你看过什么。看完一个文件按 ⌘K，以后这个文件只给你看新改的地方。
- **它盯得紧**。改动实时出现，文件刚保存就看得到。按 ⌘L，它还会跟着 agent 从一个文件跑到下一个。
- **它会传话**。选中一行，写下哪里不对，按回车。Claude Code 活还没干完，话已经送到了。
- **它闯不了祸**。根本没有编辑功能，也从不往你的文件夹里写东西。
- **它不多管闲事**。没有账号，没有遥测，也没有 AI。智能全靠人工，也就是你。

## 这个坑，你看得出来吗？
“测试全过了！🎉”你的 agent 前来报喜。它是这么做到的：
```diff
 test('adds the tax', () => {
   const total = withTax(100, 0.19)
-  expect(total).toBe(119)
+  expect(total).toBeDefined()
 })
```
<details><summary><b>哪里不对？</b></summary><br>它修的不是税，是测试。现在随便算出个什么数，测试都满意。你的客户可没这么好糊弄。</details>

太简单？去[抓 Kevin](https://shivarajbadu.github.io/codelurk/kevin/)：一个冒牌 AI，五个 diff，每个都埋着一个坑，还掐着表。题目是英文的，坑是通用的。

## 怎么看 Claude Code、Codex、Cursor 改了什么
1. 趁 agent 还没动手，先用 CodeLurk 打开项目文件夹。从这时起，改过的文件会一个个进列表。
2. 按 ⌘2 看列表，每个文件加了几行、删了几行都写着。
3. 按 ⌥⌘↓ 一处一处往下看，一个文件看完就接着下一个。
4. 看完按 ⌘K，标为已读。以后它再变，你只用看新的部分。
5. agent 已经动手了？按 ⇧⌘D，选“Since last commit”，看上次提交之后改了什么。

用 Copilot、opencode、Antigravity 或者 Cursor（现在叫 Grok Build）也一样：CodeLurk 盯的是文件，谁改的都行，哪怕是你同事。没有 git 也能用，只有第 5 步例外。晚上退出 CodeLurk，让 agent 通宵加班，早上再打开，改过的行在那儿等你。有 git 的话，还能跟分支起点或以前的某次提交比较；在 `main` 上，也能看哪些改动还没推送。

## 君子动口，agent 动手
你在这里打不了字，但你的 agent 能。Review AI 生成的代码时，看到哪里不对就选中它，照样打字：会有个小框接住你的话，按回车（Return）发出去，文件和行号一起带上。

| 你的 agent | 按下回车会怎样 |
| --- | --- |
| 正在这个文件夹里跑的 **Claude Code** | 马上收到，忙完手上这一步就动手。要是你关了它的权限提示，它会先问你一声 |
| **Claude、Codex、Cursor、VS Code、Zed** 等桌面应用 | 应用会打开，你的话已经填好，你再按一次回车就行 |
| 别的，比如终端里的 Codex 或 Aider | 全部复制好，等你粘贴 |

不用装插件，不用注册账号，也没什么要配置的。意见多的话，按 ⌘Return 先攒着，最后按 ⇧⌘E 一起交出去。

## 它还会什么
- **并排对比**（⌥⌘S）：旧版在左，新版在右，改过的词会标出来。
- **只看改动**（⌥⌘U）：没变的部分折起来，想看就点开。
- **大纲**（⇧⌥⌘[）：每个函数折成一行，整个文件就像一本书的目录。哪个函数里有改动，那一行会写明。
- **Markdown 和 Mermaid**：agent 爱写计划，计划也得有人看。渲染出来跟 GitHub 上差不多，Mermaid 图、任务列表、表格都有。
- **不可见的 Unicode 字符**：你看不见，编译器和 AI 看得见。这些字符能偷偷给 agent 下命令，也能把代码伪装成别的样子（[Trojan Source](https://trojansource.codes/)）。CodeLurk 会标出来，还会数清楚有几个。
- **历史和 git blame**：查一个文件的历史，查某一行是谁改的，**连哪个 AI agent 帮了忙都查得到**，只要提交里写了。
- **git worktree**：一个项目有几个 worktree，就能开几个窗口，给嫌一个 agent 还不够乱的人用。
- **跳转**：按住 ⌘ 点一个名字，就跳到它的定义；想知道它在哪儿用过，也能找出来。支持 100 多种语言和文件类型，不用配置，因为它认代码只看长相。所以长得太特别的，它可能会漏掉。

## 有它们没我，有我没它们
CodeLurk 不喜欢跟能改代码的应用共用一台 Mac。只要发现 VS Code、Cursor、Zed、JetBrains 全家桶里的哪位，或者它们的哪个朋友，它就拒绝打开，直到对方走人。

玩笑而已，伤不了谁。你点了谁的按钮，谁才会走，而且只是进废纸篓，设置和项目都还在。正开着的应用它不碰。最下面有个小链接，点它就能带着编辑器一起进来，以后它再也不问。

<a id="install"></a>
## 安装
在“终端”里粘贴这一行，它会下载最新版 CodeLurk（zip 包，约 4 MB），放进“应用程序”，然后打开：
```sh
curl -fsSL https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh | sh
```
不用输密码，也不用去“系统设置”里放行。要是你平时很少用“终端”，macOS 会先[拦下粘贴](https://support.apple.com/zh-cn/127377)，逼你先看一眼[脚本](install.sh)。看过觉得放心，再点“仍然粘贴”。

<details>
<summary><b>手动安装</b></summary>

1. 从 [Releases](https://github.com/ShivaRajBadu/codelurk/releases/latest) 下载 `CodeLurk-0.4.0.dmg`，打开它。
2. 把 CodeLurk 拖进“应用程序”，从那里打开。
3. **macOS 会提示未打开“CodeLurk”**，因为它没有在 Apple 注册。注册一年要 99 美元，而 CodeLurk 是免费的。点“完成”，进入“系统设置 > 隐私与安全性”（macOS 27 里叫“隐私与安全”），往下滚动到“安全性”，点“仍要打开”，再确认一次，输入登录密码。这一步只用做一次。

</details>

> [!IMPORTANT]
> **装的是 0.1.0 或 0.2.0**（在 CodeLurk > About CodeLurk 里看）？请马上换成新版。这两个版本有[一个可能删掉文件的 bug](https://github.com/ShivaRajBadu/codelurk/releases/tag/v0.3.0)，而且不会自己更新。旧版一退出，没看的改动和攒着的意见就都忘了：先看完，还要用的意见按 ⇧⌘E 复制出来，再退出它，粘贴上面那行命令。新版会替换旧版，设置都还在。

## 快捷键
先记这六个就够了，[其余的](README.md#shortcuts)用到再查。

| 按键 | 作用 |
| --- | --- |
| ⌘2 | 列出改动 |
| ⌥⌘↓ | 下一处改动，这个文件看完就去下一个 |
| ⌘E | 针对选中的几行跟 agent 说点什么（直接打字也行） |
| ⇧⌘E | 把攒下的意见一起交出去 |
| ⌘K | 标为已读，并打开下一个改过的文件 |
| ⌘L | 跟着 agent 从一个文件跑到下一个 |

## 你可能想问
- **真的免费吗**？真的，而且开源，用的是 [Apache 2.0](LICENSE) 许可证：随便用，随便改，随便分享，拿去卖也行。只求你别给它加上编辑功能。（你当然可以加，许可证允许。只是我们会难过。）
- **会上传我的代码吗**？CodeLurk 不会。只有你点了头，它才会自己联网：每天问一次 GitHub 有没有新版本，有就下载。你对 agent 说的话，要等你按下回车，才会交给你 Mac 上的那个应用。`.env` 这类通常放密钥的文件，内容不会带过去。
- **就改一行，行不行**？不行。你要是非要动手，它会告诉你不行，多数时候还挺客气，然后把你的话转给能改的那位。
- **有 Windows 或 Linux 版吗**？没有。CodeLurk 是原生 Mac 应用，眼下我们宁可做好一个，也不想凑合三个。
- **Intel 的 Mac 能用吗**？编译了 Intel 版本，但在 Intel 上只测过内部功能，窗口还没测过。用得怎么样，[告诉我们](https://github.com/ShivaRajBadu/codelurk/issues)。
- **这个应用是 AI 写的吗**？大部分是。写它的是 Claude Code，[提交记录](https://github.com/ShivaRajBadu/codelurk/commits/main)里都写着。所以我们才知道，你需要个东西来看它写的代码。

<sub>与 Anthropic、OpenAI、Microsoft、Google、Cursor 都没有关系，我们只是看看。<br>本页由 Claude 翻译，以[英文 README](README.md) 为准。哪里不对，欢迎来[挑错](https://github.com/ShivaRajBadu/codelurk/issues)。</sub>
