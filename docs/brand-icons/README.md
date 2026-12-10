# 品牌与订阅服务图标库（Brand & Subscription Icons）

用于「会回来的账单」（固定收付 / 周期订阅 / 月历视图）的品牌矢量图标库，共收录 **301** 个国内外常用服务与品牌图标（国内品牌 **135** 个、海外及全球品牌 **166** 个）。

## 商标与许可

这里的图标是各品牌的标识，名称和标识归各自的权利人所有，在本项目中只用于指明对应的服务（例如在账单列表里认出是哪一家）。它们不属于本仓库 Apache-2.0 许可的授权范围，本项目与这些品牌没有隶属、赞助或背书关系。再分发或用于其他用途前，请先确认各品牌自己的使用规范。权利人如希望移除某个图标，请提 issue。

## 目录结构

- [`svg/`](svg/)：独立的标准 SVG 矢量图标（`<slug>.svg`），内置品牌代表色，可直接用于设计稿或客户端渲染。
- App 内 `Sources/YubaiApp/Assets.xcassets/Brand-<slug>.imageset/` 用的是单色字形版：品牌方块按模板染色只看透明度，带底板或多色叠层的原稿会糊成实心块，由 [`scripts/brand-glyphs.py`](../../scripts/brand-glyphs.py) 压成一层镂空字形。
- [`catalog.json`](catalog.json)：图标索引元数据，包含中英文名称、分类、地区（`cn` / `global`）、品牌主色（`hex`）以及用于账单名称自动匹配的关键词列表（`keywords`）。

## 分类统计

| 分类 ID | 分类名称 | 数量 |
| :--- | :--- | ---: |
| `ai` | AI 与大模型 | 62 |
| `productivity` | 效率、设计与办公软件 | 47 |
| `cloud_dev` | 开发者与云服务 | 26 |
| `ecommerce` | 电商、独立站与商业工具 | 30 |
| `media` | 流媒体影音、音乐与阅读 | 30 |
| `gaming_social` | 社交与游戏订阅 | 31 |
| `finance` | 银行、支付与金融 | 33 |
| `utilities_mobility` | 运营商、出行与生活缴费 | 16 |
| `lifestyle` | 餐饮、硬件与消费品牌 | 26 |

## 图标清单

### AI 与大模型（62）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/chatgpt.svg" width="24" height="24" alt="ChatGPT" /> | `chatgpt` | ChatGPT | ChatGPT | 全球 | `#10A37F` | ChatGPT、OpenAI、GPT-4、ChatGPT Plus |
| <img src="svg/openai.svg" width="24" height="24" alt="OpenAI" /> | `openai` | OpenAI | OpenAI | 全球 | `#10A37F` | OpenAI、GPT、API |
| <img src="svg/sora.svg" width="24" height="24" alt="Sora" /> | `sora` | Sora | Sora | 全球 | `#0066FF` | Sora、OpenAI Sora |
| <img src="svg/claude.svg" width="24" height="24" alt="Claude" /> | `claude` | Claude | Claude | 全球 | `#D97757` | Claude、Claude Pro、Claude Max、Anthropic |
| <img src="svg/claudecode.svg" width="24" height="24" alt="Claude Code" /> | `claudecode` | Claude Code | Claude Code | 全球 | `#D97757` | Claude Code、Anthropic CLI |
| <img src="svg/anthropic.svg" width="24" height="24" alt="Anthropic" /> | `anthropic` | Anthropic | Anthropic | 全球 | `#191919` | Anthropic、Claude API |
| <img src="svg/gemini.svg" width="24" height="24" alt="Google Gemini" /> | `gemini` | Gemini | Google Gemini | 全球 | `#4E86F6` | Gemini、Google AI、Gemini Advanced、Bard |
| <img src="svg/notebooklm.svg" width="24" height="24" alt="NotebookLM" /> | `notebooklm` | NotebookLM | NotebookLM | 全球 | `#1A73E8` | NotebookLM、Google NotebookLM |
| <img src="svg/perplexity.svg" width="24" height="24" alt="Perplexity" /> | `perplexity` | Perplexity | Perplexity | 全球 | `#20808D` | Perplexity、Perplexity Pro |
| <img src="svg/midjourney.svg" width="24" height="24" alt="Midjourney" /> | `midjourney` | Midjourney | Midjourney | 全球 | `#111111` | Midjourney、MJ |
| <img src="svg/cursor.svg" width="24" height="24" alt="Cursor" /> | `cursor` | Cursor | Cursor | 全球 | `#111111` | Cursor、Cursor Pro |
| <img src="svg/windsurf.svg" width="24" height="24" alt="Windsurf" /> | `windsurf` | Windsurf | Windsurf | 全球 | `#09B6A2` | Windsurf、Codeium |
| <img src="svg/github-copilot.svg" width="24" height="24" alt="GitHub Copilot" /> | `github-copilot` | GitHub Copilot | GitHub Copilot | 全球 | `#000000` | GitHub Copilot、Copilot |
| <img src="svg/grok.svg" width="24" height="24" alt="Grok" /> | `grok` | Grok | Grok | 全球 | `#111111` | Grok、SuperGrok、xAI |
| <img src="svg/xai.svg" width="24" height="24" alt="xAI" /> | `xai` | xAI | xAI | 全球 | `#111111` | xAI、Grok API |
| <img src="svg/poe.svg" width="24" height="24" alt="Poe" /> | `poe` | Poe | Poe | 全球 | `#5B4AE6` | Poe、Quora Poe |
| <img src="svg/elevenlabs.svg" width="24" height="24" alt="ElevenLabs" /> | `elevenlabs` | ElevenLabs | ElevenLabs | 全球 | `#111111` | ElevenLabs、AI配音、TTS |
| <img src="svg/runway.svg" width="24" height="24" alt="Runway" /> | `runway` | Runway | Runway | 全球 | `#111111` | Runway、Gen-3 |
| <img src="svg/suno.svg" width="24" height="24" alt="Suno" /> | `suno` | Suno | Suno | 全球 | `#FF5722` | Suno、AI音乐 |
| <img src="svg/udio.svg" width="24" height="24" alt="Udio" /> | `udio` | Udio | Udio | 全球 | `#E91E63` | Udio |
| <img src="svg/flux.svg" width="24" height="24" alt="Flux" /> | `flux` | Flux | Flux | 全球 | `#111111` | Flux、Black Forest Labs |
| <img src="svg/ideogram.svg" width="24" height="24" alt="Ideogram" /> | `ideogram` | Ideogram | Ideogram | 全球 | `#111111` | Ideogram |
| <img src="svg/luma.svg" width="24" height="24" alt="Luma Dream Machine" /> | `luma` | Luma | Luma Dream Machine | 全球 | `#111111` | Luma、Dream Machine |
| <img src="svg/pika.svg" width="24" height="24" alt="Pika" /> | `pika` | Pika | Pika | 全球 | `#F5A623` | Pika、Pika Art |
| <img src="svg/huggingface.svg" width="24" height="24" alt="Hugging Face" /> | `huggingface` | Hugging Face | Hugging Face | 全球 | `#FFD21E` | Hugging Face、HF |
| <img src="svg/replicate.svg" width="24" height="24" alt="Replicate" /> | `replicate` | Replicate | Replicate | 全球 | `#111111` | Replicate |
| <img src="svg/mistral.svg" width="24" height="24" alt="Mistral AI" /> | `mistral` | Mistral AI | Mistral AI | 全球 | `#FA520F` | Mistral、Le Chat |
| <img src="svg/cohere.svg" width="24" height="24" alt="Cohere" /> | `cohere` | Cohere | Cohere | 全球 | `#39594D` | Cohere |
| <img src="svg/ollama.svg" width="24" height="24" alt="Ollama" /> | `ollama` | Ollama | Ollama | 全球 | `#111111` | Ollama |
| <img src="svg/openrouter.svg" width="24" height="24" alt="OpenRouter" /> | `openrouter` | OpenRouter | OpenRouter | 全球 | `#6366F1` | OpenRouter |
| <img src="svg/adobe-firefly.svg" width="24" height="24" alt="Adobe Firefly" /> | `adobe-firefly` | Adobe Firefly | Adobe Firefly | 全球 | `#EB1000` | Adobe Firefly、Firefly |
| <img src="svg/v0.svg" width="24" height="24" alt="v0" /> | `v0` | v0 | v0 | 全球 | `#111111` | v0、v0.dev、Vercel v0 |
| <img src="svg/lovable.svg" width="24" height="24" alt="Lovable" /> | `lovable` | Lovable | Lovable | 全球 | `#FF4F5A` | Lovable、lovable.dev |
| <img src="svg/manus.svg" width="24" height="24" alt="Manus" /> | `manus` | Manus | Manus | 全球 | `#111111` | Manus、Manus AI |
| <img src="svg/cherrystudio.svg" width="24" height="24" alt="Cherry Studio" /> | `cherrystudio` | Cherry Studio | Cherry Studio | 国内 | `#FF4D4F` | Cherry Studio |
| <img src="svg/deepseek.svg" width="24" height="24" alt="DeepSeek" /> | `deepseek` | 深度求索 (DeepSeek) | DeepSeek | 国内 | `#4D6BFE` | DeepSeek、深度求索、DeepSeek API |
| <img src="svg/kimi.svg" width="24" height="24" alt="Kimi" /> | `kimi` | Kimi (月之暗面) | Kimi | 国内 | `#111111` | Kimi、月之暗面、Kimi智能助手 |
| <img src="svg/moonshot.svg" width="24" height="24" alt="Moonshot AI" /> | `moonshot` | 月之暗面 (Moonshot) | Moonshot AI | 国内 | `#16191E` | Moonshot、月之暗面、Moonshot API |
| <img src="svg/qwen.svg" width="24" height="24" alt="Qwen" /> | `qwen` | 通义千问 (Qwen) | Qwen | 国内 | `#615CED` | 通义千问、千问、Qwen、通义 |
| <img src="svg/doubao.svg" width="24" height="24" alt="Doubao" /> | `doubao` | 豆包 (Doubao) | Doubao | 国内 | `#3B70FC` | 豆包、Doubao、字节豆包 |
| <img src="svg/jimeng.svg" width="24" height="24" alt="Jimeng AI" /> | `jimeng` | 即梦 AI | Jimeng AI | 国内 | `#00C8FF` | 即梦、即梦AI、Jimeng |
| <img src="svg/trae.svg" width="24" height="24" alt="Trae" /> | `trae` | Trae | Trae | 国内 | `#32F08C` | Trae、字节Trae |
| <img src="svg/zhipu.svg" width="24" height="24" alt="Zhipu AI" /> | `zhipu` | 智谱清言 (GLM) | Zhipu AI | 国内 | `#3859FF` | 智谱、智谱清言、ChatGLM、GLM |
| <img src="svg/wenxin.svg" width="24" height="24" alt="ERNIE Bot" /> | `wenxin` | 文心一言 | ERNIE Bot | 国内 | `#2932E1` | 文心一言、百度文心、ERNIE、文心 |
| <img src="svg/hunyuan.svg" width="24" height="24" alt="Tencent Hunyuan" /> | `hunyuan` | 腾讯混元 | Tencent Hunyuan | 国内 | `#0052D9` | 腾讯混元、混元、Hunyuan |
| <img src="svg/yuanbao.svg" width="24" height="24" alt="Tencent Yuanbao" /> | `yuanbao` | 腾讯元宝 | Tencent Yuanbao | 国内 | `#00C896` | 腾讯元宝、元宝、Yuanbao |
| <img src="svg/spark.svg" width="24" height="24" alt="iFlytek Spark" /> | `spark` | 讯飞星火 | iFlytek Spark | 国内 | `#0066FF` | 讯飞星火、科大讯飞、星火大模型 |
| <img src="svg/baichuan.svg" width="24" height="24" alt="Baichuan AI" /> | `baichuan` | 百川智能 | Baichuan AI | 国内 | `#FF6A00` | 百川、百川智能、Baichuan |
| <img src="svg/minimax.svg" width="24" height="24" alt="MiniMax" /> | `minimax` | MiniMax | MiniMax | 国内 | `#F23F5D` | MiniMax、稀宇科技 |
| <img src="svg/hailuo.svg" width="24" height="24" alt="Hailuo AI" /> | `hailuo` | 海螺 AI | Hailuo AI | 国内 | `#635BFF` | 海螺AI、海螺、Hailuo |
| <img src="svg/kling.svg" width="24" height="24" alt="Kling AI" /> | `kling` | 可灵 AI | Kling AI | 国内 | `#00E599` | 可灵、可灵AI、Kling、快手可灵 |
| <img src="svg/vidu.svg" width="24" height="24" alt="Vidu" /> | `vidu` | Vidu | Vidu | 国内 | `#2563EB` | Vidu、生数科技 |
| <img src="svg/stepfun.svg" width="24" height="24" alt="StepFun" /> | `stepfun` | 阶跃星辰 (跃问) | StepFun | 国内 | `#0066FF` | 阶跃星辰、跃问、StepFun |
| <img src="svg/yi.svg" width="24" height="24" alt="01.AI (Yi)" /> | `yi` | 零一万物 | 01.AI (Yi) | 国内 | `#00474F` | 零一万物、万知、Yi、01.AI |
| <img src="svg/coze.svg" width="24" height="24" alt="Coze" /> | `coze` | 扣子 (Coze) | Coze | 国内 | `#4E40E5` | 扣子、Coze |
| <img src="svg/dify.svg" width="24" height="24" alt="Dify" /> | `dify` | Dify | Dify | 国内 | `#0033FF` | Dify |
| <img src="svg/siliconcloud.svg" width="24" height="24" alt="SiliconFlow" /> | `siliconcloud` | 硅基流动 (SiliconCloud) | SiliconFlow | 国内 | `#7C3AED` | 硅基流动、SiliconCloud、SiliconFlow |
| <img src="svg/volcengine.svg" width="24" height="24" alt="Volcengine" /> | `volcengine` | 火山引擎 (火山方舟) | Volcengine | 国内 | `#1664FF` | 火山引擎、火山方舟、Volcengine |
| <img src="svg/sensenova.svg" width="24" height="24" alt="SenseNova" /> | `sensenova` | 商汤日日新 | SenseNova | 国内 | `#5C33F6` | 商汤、日日新、SenseNova |
| <img src="svg/modelscope.svg" width="24" height="24" alt="ModelScope" /> | `modelscope` | 魔搭社区 (ModelScope) | ModelScope | 国内 | `#624AFF` | 魔搭、ModelScope |
| <img src="svg/bailian.svg" width="24" height="24" alt="Alibaba Cloud Bailian" /> | `bailian` | 阿里云百炼 | Alibaba Cloud Bailian | 国内 | `#615CED` | 百炼、阿里云百炼、DashScope |
| <img src="svg/skywork.svg" width="24" height="24" alt="Skywork" /> | `skywork` | 天工 AI | Skywork | 国内 | `#2B5AED` | 天工、天工AI、昆仑万维 |

### 效率、设计与办公软件（47）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/apple.svg" width="24" height="24" alt="Apple" /> | `apple` | Apple (Apple One) | Apple | 全球 | `#111111` | Apple、苹果、Apple One、AppleCare+ |
| <img src="svg/icloud.svg" width="24" height="24" alt="iCloud+" /> | `icloud` | iCloud+ | iCloud+ | 全球 | `#3693F3` | iCloud、iCloud+、云空间 |
| <img src="svg/app-store.svg" width="24" height="24" alt="App Store" /> | `app-store` | App Store | App Store | 全球 | `#0D96F6` | App Store、应用商店、苹果订阅 |
| <img src="svg/notion.svg" width="24" height="24" alt="Notion" /> | `notion` | Notion | Notion | 全球 | `#111111` | Notion、Notion AI |
| <img src="svg/figma.svg" width="24" height="24" alt="Figma" /> | `figma` | Figma | Figma | 全球 | `#F24E1E` | Figma、FigJam |
| <img src="svg/adobe.svg" width="24" height="24" alt="Adobe Creative Cloud" /> | `adobe` | Adobe (Creative Cloud) | Adobe Creative Cloud | 全球 | `#FA0F00` | Adobe、Creative Cloud、Photoshop、Lightroom |
| <img src="svg/capcut.svg" width="24" height="24" alt="CapCut" /> | `capcut` | 剪映 (CapCut) | CapCut | 国内 | `#111111` | 剪映、剪映SVIP、CapCut |
| <img src="svg/slack.svg" width="24" height="24" alt="Slack" /> | `slack` | Slack | Slack | 全球 | `#4A154B` | Slack |
| <img src="svg/zoom.svg" width="24" height="24" alt="Zoom" /> | `zoom` | Zoom | Zoom | 全球 | `#0B5CFF` | Zoom、Zoom视频会议 |
| <img src="svg/microsoft.svg" width="24" height="24" alt="Microsoft" /> | `microsoft` | 微软 (Microsoft) | Microsoft | 全球 | `#00A4EF` | Microsoft、微软 |
| <img src="svg/microsoft-365.svg" width="24" height="24" alt="Microsoft 365" /> | `microsoft-365` | Microsoft 365 (Office) | Microsoft 365 | 全球 | `#D83B01` | Microsoft 365、Office 365、Office、OneDrive |
| <img src="svg/google.svg" width="24" height="24" alt="Google" /> | `google` | Google | Google | 全球 | `#4285F4` | Google、谷歌 |
| <img src="svg/google-drive.svg" width="24" height="24" alt="Google One / Drive" /> | `google-drive` | Google One (云端硬盘) | Google One / Drive | 全球 | `#4285F4` | Google One、Google Drive、谷歌云盘 |
| <img src="svg/dropbox.svg" width="24" height="24" alt="Dropbox" /> | `dropbox` | Dropbox | Dropbox | 全球 | `#0061FF` | Dropbox |
| <img src="svg/1password.svg" width="24" height="24" alt="1Password" /> | `1password` | 1Password | 1Password | 全球 | `#3B66BC` | 1Password |
| <img src="svg/bitwarden.svg" width="24" height="24" alt="Bitwarden" /> | `bitwarden` | Bitwarden | Bitwarden | 全球 | `#175DDC` | Bitwarden |
| <img src="svg/setapp.svg" width="24" height="24" alt="Setapp" /> | `setapp` | Setapp | Setapp | 全球 | `#E6884B` | Setapp |
| <img src="svg/raycast.svg" width="24" height="24" alt="Raycast" /> | `raycast` | Raycast | Raycast | 全球 | `#FF6363` | Raycast、Raycast Pro |
| <img src="svg/linear.svg" width="24" height="24" alt="Linear" /> | `linear` | Linear | Linear | 全球 | `#5E6AD2` | Linear |
| <img src="svg/obsidian.svg" width="24" height="24" alt="Obsidian" /> | `obsidian` | Obsidian | Obsidian | 全球 | `#7C3AED` | Obsidian、Obsidian Sync |
| <img src="svg/evernote.svg" width="24" height="24" alt="Evernote" /> | `evernote` | 印象笔记 (Evernote) | Evernote | 全球 | `#00A82D` | 印象笔记、Evernote |
| <img src="svg/todoist.svg" width="24" height="24" alt="Todoist" /> | `todoist` | Todoist | Todoist | 全球 | `#E44332` | Todoist |
| <img src="svg/ticktick.svg" width="24" height="24" alt="TickTick" /> | `ticktick` | 滴答清单 (TickTick) | TickTick | 国内 | `#4772FA` | 滴答清单、TickTick |
| <img src="svg/canva.svg" width="24" height="24" alt="Canva" /> | `canva` | 可画 (Canva) | Canva | 全球 | `#00C4CC` | Canva、可画、Canva Pro |
| <img src="svg/framer.svg" width="24" height="24" alt="Framer" /> | `framer` | Framer | Framer | 全球 | `#0055FF` | Framer |
| <img src="svg/webflow.svg" width="24" height="24" alt="Webflow" /> | `webflow` | Webflow | Webflow | 全球 | `#146EF5` | Webflow |
| <img src="svg/sketch.svg" width="24" height="24" alt="Sketch" /> | `sketch` | Sketch | Sketch | 全球 | `#F7B500` | Sketch |
| <img src="svg/miro.svg" width="24" height="24" alt="Miro" /> | `miro` | Miro | Miro | 全球 | `#050038` | Miro |
| <img src="svg/airtable.svg" width="24" height="24" alt="Airtable" /> | `airtable` | Airtable | Airtable | 全球 | `#18BFFF` | Airtable |
| <img src="svg/zapier.svg" width="24" height="24" alt="Zapier" /> | `zapier` | Zapier | Zapier | 全球 | `#FF4F00` | Zapier |
| <img src="svg/n8n.svg" width="24" height="24" alt="n8n" /> | `n8n` | n8n | n8n | 全球 | `#EA4B71` | n8n |
| <img src="svg/make.svg" width="24" height="24" alt="Make" /> | `make` | Make | Make | 全球 | `#6D00CC` | Make、Integromat |
| <img src="svg/deepl.svg" width="24" height="24" alt="DeepL" /> | `deepl` | DeepL 翻译 | DeepL | 全球 | `#0F2B46` | DeepL、DeepL Pro |
| <img src="svg/grammarly.svg" width="24" height="24" alt="Grammarly" /> | `grammarly` | Grammarly | Grammarly | 全球 | `#15C39A` | Grammarly |
| <img src="svg/duolingo.svg" width="24" height="24" alt="Duolingo" /> | `duolingo` | 多邻国 (Duolingo) | Duolingo | 全球 | `#58CC02` | 多邻国、Duolingo、Super Duolingo |
| <img src="svg/arc.svg" width="24" height="24" alt="Arc Browser" /> | `arc` | Arc | Arc Browser | 全球 | `#FC3867` | Arc |
| <img src="svg/tailscale.svg" width="24" height="24" alt="Tailscale" /> | `tailscale` | Tailscale | Tailscale | 全球 | `#242424` | Tailscale |
| <img src="svg/plex.svg" width="24" height="24" alt="Plex" /> | `plex` | Plex Pass | Plex | 全球 | `#E5A00D` | Plex、Plex Pass |
| <img src="svg/feishu.svg" width="24" height="24" alt="Feishu / Lark" /> | `feishu` | 飞书 (Feishu) | Feishu / Lark | 国内 | `#00D6B9` | 飞书、Lark、Feishu |
| <img src="svg/dingtalk.svg" width="24" height="24" alt="DingTalk" /> | `dingtalk` | 钉钉 (DingTalk) | DingTalk | 国内 | `#0089FF` | 钉钉、DingTalk |
| <img src="svg/wecom.svg" width="24" height="24" alt="WeCom" /> | `wecom` | 企业微信 | WeCom | 国内 | `#2B7BF6` | 企业微信、企微、WeCom |
| <img src="svg/wps.svg" width="24" height="24" alt="WPS Office" /> | `wps` | WPS Office (超级会员) | WPS Office | 国内 | `#EA3E23` | WPS、WPS会员、WPS超级会员、金山文档 |
| <img src="svg/yuque.svg" width="24" height="24" alt="Yuque" /> | `yuque` | 语雀 (Yuque) | Yuque | 国内 | `#00B96B` | 语雀、Yuque |
| <img src="svg/siyuan.svg" width="24" height="24" alt="SiYuan" /> | `siyuan` | 思源笔记 | SiYuan | 国内 | `#D23F31` | 思源笔记、SiYuan |
| <img src="svg/baidu-wangpan.svg" width="24" height="24" alt="Baidu Wangpan" /> | `baidu-wangpan` | 百度网盘 (SVIP) | Baidu Wangpan | 国内 | `#06A7FF` | 百度网盘、百度云、网盘SVIP |
| <img src="svg/aliyun-drive.svg" width="24" height="24" alt="Aliyun Drive" /> | `aliyun-drive` | 阿里云盘 | Aliyun Drive | 国内 | `#636BFF` | 阿里云盘、阿里网盘 |
| <img src="svg/quark.svg" width="24" height="24" alt="Quark" /> | `quark` | 夸克网盘 (Quark) | Quark | 国内 | `#4E6EF2` | 夸克、夸克网盘、Quark |

### 开发者与云服务（26）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/github.svg" width="24" height="24" alt="GitHub" /> | `github` | GitHub | GitHub | 全球 | `#181717` | GitHub、GitHub Pro |
| <img src="svg/gitlab.svg" width="24" height="24" alt="GitLab" /> | `gitlab` | GitLab | GitLab | 全球 | `#FC6D26` | GitLab |
| <img src="svg/gitee.svg" width="24" height="24" alt="Gitee" /> | `gitee` | Gitee (码云) | Gitee | 国内 | `#C71D23` | Gitee、码云 |
| <img src="svg/vercel.svg" width="24" height="24" alt="Vercel" /> | `vercel` | Vercel | Vercel | 全球 | `#111111` | Vercel、Vercel Pro |
| <img src="svg/cloudflare.svg" width="24" height="24" alt="Cloudflare" /> | `cloudflare` | Cloudflare | Cloudflare | 全球 | `#F38020` | Cloudflare、域名续费、R2 |
| <img src="svg/netlify.svg" width="24" height="24" alt="Netlify" /> | `netlify` | Netlify | Netlify | 全球 | `#00C7B7` | Netlify |
| <img src="svg/digitalocean.svg" width="24" height="24" alt="DigitalOcean" /> | `digitalocean` | DigitalOcean | DigitalOcean | 全球 | `#0080FF` | DigitalOcean |
| <img src="svg/aws.svg" width="24" height="24" alt="Amazon Web Services" /> | `aws` | AWS (亚马逊云) | Amazon Web Services | 全球 | `#FF9900` | AWS、Amazon Web Services、亚马逊云 |
| <img src="svg/google-cloud.svg" width="24" height="24" alt="Google Cloud" /> | `google-cloud` | Google Cloud (GCP) | Google Cloud | 全球 | `#4285F4` | Google Cloud、GCP |
| <img src="svg/azure.svg" width="24" height="24" alt="Microsoft Azure" /> | `azure` | Microsoft Azure | Microsoft Azure | 全球 | `#0078D4` | Azure、Microsoft Azure |
| <img src="svg/supabase.svg" width="24" height="24" alt="Supabase" /> | `supabase` | Supabase | Supabase | 全球 | `#3ECF8E` | Supabase |
| <img src="svg/firebase.svg" width="24" height="24" alt="Firebase" /> | `firebase` | Firebase | Firebase | 全球 | `#DD2C00` | Firebase |
| <img src="svg/railway.svg" width="24" height="24" alt="Railway" /> | `railway` | Railway | Railway | 全球 | `#0B0D0E` | Railway |
| <img src="svg/render.svg" width="24" height="24" alt="Render" /> | `render` | Render | Render | 全球 | `#46E3B7` | Render |
| <img src="svg/flydotio.svg" width="24" height="24" alt="Fly.io" /> | `flydotio` | Fly.io | Fly.io | 全球 | `#7B3BE2` | Fly.io |
| <img src="svg/zeabur.svg" width="24" height="24" alt="Zeabur" /> | `zeabur` | Zeabur | Zeabur | 国内 | `#6366F1` | Zeabur |
| <img src="svg/docker.svg" width="24" height="24" alt="Docker" /> | `docker` | Docker | Docker | 全球 | `#2496ED` | Docker、Docker Hub |
| <img src="svg/jetbrains.svg" width="24" height="24" alt="JetBrains" /> | `jetbrains` | JetBrains (All Products Pack) | JetBrains | 全球 | `#111111` | JetBrains、IntelliJ、PyCharm、WebStorm |
| <img src="svg/replit.svg" width="24" height="24" alt="Replit" /> | `replit` | Replit | Replit | 全球 | `#F26207` | Replit、Replit Core |
| <img src="svg/postman.svg" width="24" height="24" alt="Postman" /> | `postman` | Postman | Postman | 全球 | `#FF6C37` | Postman |
| <img src="svg/npm.svg" width="24" height="24" alt="npm" /> | `npm` | npm | npm | 全球 | `#CB3837` | npm |
| <img src="svg/alibaba-cloud.svg" width="24" height="24" alt="Alibaba Cloud" /> | `alibaba-cloud` | 阿里云 (Alibaba Cloud) | Alibaba Cloud | 国内 | `#FF6A00` | 阿里云、ECS、OSS、Alibaba Cloud |
| <img src="svg/tencent-cloud.svg" width="24" height="24" alt="Tencent Cloud" /> | `tencent-cloud` | 腾讯云 (Tencent Cloud) | Tencent Cloud | 国内 | `#0052D9` | 腾讯云、轻量应用服务器、DNSPod、Tencent Cloud |
| <img src="svg/huawei-cloud.svg" width="24" height="24" alt="Huawei Cloud" /> | `huawei-cloud` | 华为云 (Huawei Cloud) | Huawei Cloud | 国内 | `#E60012` | 华为云、Huawei Cloud |
| <img src="svg/baidu-cloud.svg" width="24" height="24" alt="Baidu AI Cloud" /> | `baidu-cloud` | 百度智能云 | Baidu AI Cloud | 国内 | `#1068E9` | 百度智能云、百度云 |
| <img src="svg/qiniu.svg" width="24" height="24" alt="Qiniu Cloud" /> | `qiniu` | 七牛云 | Qiniu Cloud | 国内 | `#07BEFF` | 七牛云、Qiniu |

### 电商、独立站与商业工具（30）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/shopify.svg" width="24" height="24" alt="Shopify" /> | `shopify` | Shopify | Shopify | 全球 | `#7AB55C` | Shopify、独立站 |
| <img src="svg/stripe.svg" width="24" height="24" alt="Stripe" /> | `stripe` | Stripe | Stripe | 全球 | `#635BFF` | Stripe |
| <img src="svg/paypal.svg" width="24" height="24" alt="PayPal" /> | `paypal` | PayPal | PayPal | 全球 | `#00457C` | PayPal、贝宝 |
| <img src="svg/wise.svg" width="24" height="24" alt="Wise" /> | `wise` | Wise | Wise | 全球 | `#9FE870` | Wise、TransferWise |
| <img src="svg/revolut.svg" width="24" height="24" alt="Revolut" /> | `revolut` | Revolut | Revolut | 全球 | `#191C1F` | Revolut |
| <img src="svg/patreon.svg" width="24" height="24" alt="Patreon" /> | `patreon` | Patreon | Patreon | 全球 | `#F96854` | Patreon |
| <img src="svg/substack.svg" width="24" height="24" alt="Substack" /> | `substack` | Substack | Substack | 全球 | `#FF6719` | Substack |
| <img src="svg/gumroad.svg" width="24" height="24" alt="Gumroad" /> | `gumroad` | Gumroad | Gumroad | 全球 | `#FF90E8` | Gumroad |
| <img src="svg/wordpress.svg" width="24" height="24" alt="WordPress" /> | `wordpress` | WordPress | WordPress | 全球 | `#21759B` | WordPress |
| <img src="svg/squarespace.svg" width="24" height="24" alt="Squarespace" /> | `squarespace` | Squarespace | Squarespace | 全球 | `#111111` | Squarespace |
| <img src="svg/wix.svg" width="24" height="24" alt="Wix" /> | `wix` | Wix | Wix | 全球 | `#0C6EFC` | Wix |
| <img src="svg/godaddy.svg" width="24" height="24" alt="GoDaddy" /> | `godaddy` | GoDaddy | GoDaddy | 全球 | `#1BDBDB` | GoDaddy |
| <img src="svg/namecheap.svg" width="24" height="24" alt="Namecheap" /> | `namecheap` | Namecheap | Namecheap | 全球 | `#DE3723` | Namecheap、域名 |
| <img src="svg/amazon.svg" width="24" height="24" alt="Amazon" /> | `amazon` | 亚马逊 (Amazon) | Amazon | 全球 | `#FF9900` | Amazon、亚马逊 |
| <img src="svg/amazon-prime.svg" width="24" height="24" alt="Amazon Prime" /> | `amazon-prime` | Amazon Prime | Amazon Prime | 全球 | `#00A8E1` | Amazon Prime、Prime会员 |
| <img src="svg/ebay.svg" width="24" height="24" alt="eBay" /> | `ebay` | eBay | eBay | 全球 | `#E53238` | eBay |
| <img src="svg/etsy.svg" width="24" height="24" alt="Etsy" /> | `etsy` | Etsy | Etsy | 全球 | `#F16521` | Etsy |
| <img src="svg/taobao.svg" width="24" height="24" alt="Taobao" /> | `taobao` | 淘宝 (88VIP) | Taobao | 国内 | `#FF5000` | 淘宝、88VIP、88vip、淘宝省钱卡 |
| <img src="svg/tmall.svg" width="24" height="24" alt="Tmall" /> | `tmall` | 天猫 (Tmall) | Tmall | 国内 | `#FF0036` | 天猫、天猫超市、Tmall |
| <img src="svg/jd.svg" width="24" height="24" alt="JD.com" /> | `jd` | 京东 (京东PLUS) | JD.com | 国内 | `#E1251B` | 京东、京东PLUS、PLUS会员、JD |
| <img src="svg/pinduoduo.svg" width="24" height="24" alt="Pinduoduo" /> | `pinduoduo` | 拼多多 (省钱月卡) | Pinduoduo | 国内 | `#E02E24` | 拼多多、多多买菜、省钱月卡、PDD |
| <img src="svg/meituan.svg" width="24" height="24" alt="Meituan" /> | `meituan` | 美团 (神券节/会员) | Meituan | 国内 | `#FFD000` | 美团、美团外卖、美团会员、美团神会员 |
| <img src="svg/dianping.svg" width="24" height="24" alt="Dianping" /> | `dianping` | 大众点评 | Dianping | 国内 | `#FF6633` | 大众点评、点评 |
| <img src="svg/eleme.svg" width="24" height="24" alt="Ele.me" /> | `eleme` | 饿了么 (吃货卡) | Ele.me | 国内 | `#0097FF` | 饿了么、超级吃货卡、淘宝闪购 |
| <img src="svg/hema.svg" width="24" height="24" alt="Freshippo (Hema)" /> | `hema` | 盒马 (X会员) | Freshippo (Hema) | 国内 | `#0091FF` | 盒马、盒马鲜生、盒马X会员 |
| <img src="svg/sams-club.svg" width="24" height="24" alt="Sam's Club" /> | `sams-club` | 山姆会员商店 | Sam's Club | 国内 | `#0062AD` | 山姆、山姆会员、Sam's Club |
| <img src="svg/costco.svg" width="24" height="24" alt="Costco" /> | `costco` | 开市客 (Costco) | Costco | 国内 | `#E31837` | 开市客、Costco |
| <img src="svg/ikea.svg" width="24" height="24" alt="IKEA" /> | `ikea` | 宜家 (IKEA) | IKEA | 全球 | `#0058A3` | 宜家、IKEA |
| <img src="svg/uniqlo.svg" width="24" height="24" alt="Uniqlo" /> | `uniqlo` | 优衣库 (Uniqlo) | Uniqlo | 全球 | `#FF0000` | 优衣库、Uniqlo |
| <img src="svg/afdian.svg" width="24" height="24" alt="Afdian" /> | `afdian` | 爱发电 (Afdian) | Afdian | 国内 | `#946CE6` | 爱发电、Afdian |

### 流媒体影音、音乐与阅读（30）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/netflix.svg" width="24" height="24" alt="Netflix" /> | `netflix` | Netflix (奈飞) | Netflix | 全球 | `#E50914` | Netflix、奈飞、网飞 |
| <img src="svg/youtube.svg" width="24" height="24" alt="YouTube" /> | `youtube` | YouTube Premium | YouTube | 全球 | `#FF0000` | YouTube、YouTube Premium、油管 |
| <img src="svg/youtube-music.svg" width="24" height="24" alt="YouTube Music" /> | `youtube-music` | YouTube Music | YouTube Music | 全球 | `#FF0000` | YouTube Music |
| <img src="svg/spotify.svg" width="24" height="24" alt="Spotify" /> | `spotify` | Spotify | Spotify | 全球 | `#1ED760` | Spotify、声破天 |
| <img src="svg/apple-music.svg" width="24" height="24" alt="Apple Music" /> | `apple-music` | Apple Music | Apple Music | 全球 | `#FA243C` | Apple Music、苹果音乐 |
| <img src="svg/apple-tv.svg" width="24" height="24" alt="Apple TV+" /> | `apple-tv` | Apple TV+ | Apple TV+ | 全球 | `#111111` | Apple TV+、Apple TV |
| <img src="svg/apple-podcasts.svg" width="24" height="24" alt="Apple Podcasts" /> | `apple-podcasts` | Apple 播客 | Apple Podcasts | 全球 | `#9933CC` | Apple Podcasts、苹果播客 |
| <img src="svg/disney-plus.svg" width="24" height="24" alt="Disney+" /> | `disney-plus` | Disney+ | Disney+ | 全球 | `#113CCF` | Disney+、迪士尼+ |
| <img src="svg/hbo.svg" width="24" height="24" alt="HBO Max" /> | `hbo` | HBO Max | HBO Max | 全球 | `#5822B4` | HBO、HBO Max、Max |
| <img src="svg/prime-video.svg" width="24" height="24" alt="Prime Video" /> | `prime-video` | Prime Video | Prime Video | 全球 | `#00A8E1` | Prime Video |
| <img src="svg/audible.svg" width="24" height="24" alt="Audible" /> | `audible` | Audible | Audible | 全球 | `#F8991C` | Audible |
| <img src="svg/twitch.svg" width="24" height="24" alt="Twitch" /> | `twitch` | Twitch | Twitch | 全球 | `#9146FF` | Twitch |
| <img src="svg/soundcloud.svg" width="24" height="24" alt="SoundCloud" /> | `soundcloud` | SoundCloud | SoundCloud | 全球 | `#FF3300` | SoundCloud |
| <img src="svg/tidal.svg" width="24" height="24" alt="Tidal" /> | `tidal` | Tidal | Tidal | 全球 | `#111111` | Tidal |
| <img src="svg/bilibili.svg" width="24" height="24" alt="Bilibili" /> | `bilibili` | 哔哩哔哩 (大会员) | Bilibili | 国内 | `#00A1D6` | 哔哩哔哩、B站、大会员、B站大会员 |
| <img src="svg/iqiyi.svg" width="24" height="24" alt="iQIYI" /> | `iqiyi` | 爱奇艺 (黄金VIP) | iQIYI | 国内 | `#00BE06` | 爱奇艺、奇异果、爱奇艺VIP、iQIYI |
| <img src="svg/tencent-video.svg" width="24" height="24" alt="Tencent Video" /> | `tencent-video` | 腾讯视频 (VIP) | Tencent Video | 国内 | `#FF7F00` | 腾讯视频、云视听极光、腾讯VIP |
| <img src="svg/youku.svg" width="24" height="24" alt="Youku" /> | `youku` | 优酷视频 (VIP) | Youku | 国内 | `#00A0E9` | 优酷、优酷VIP、酷喵 |
| <img src="svg/mango-tv.svg" width="24" height="24" alt="Mango TV" /> | `mango-tv` | 芒果TV | Mango TV | 国内 | `#FF5F00` | 芒果TV、芒果会员 |
| <img src="svg/xigua.svg" width="24" height="24" alt="Xigua Video" /> | `xigua` | 西瓜视频 | Xigua Video | 国内 | `#FB2244` | 西瓜视频 |
| <img src="svg/netease-cloud-music.svg" width="24" height="24" alt="NetEase Cloud Music" /> | `netease-cloud-music` | 网易云音乐 (黑胶VIP) | NetEase Cloud Music | 国内 | `#E60026` | 网易云音乐、网易云、黑胶VIP、黑胶会员 |
| <img src="svg/qq-music.svg" width="24" height="24" alt="QQ Music" /> | `qq-music` | QQ音乐 (绿钻) | QQ Music | 国内 | `#FECE00` | QQ音乐、豪华绿钻、绿钻 |
| <img src="svg/kugou-music.svg" width="24" height="24" alt="Kugou Music" /> | `kugou-music` | 酷狗音乐 | Kugou Music | 国内 | `#0085FF` | 酷狗音乐、酷狗 |
| <img src="svg/ximalaya.svg" width="24" height="24" alt="Ximalaya" /> | `ximalaya` | 喜马拉雅 (VIP) | Ximalaya | 国内 | `#F86442` | 喜马拉雅、喜马拉雅VIP |
| <img src="svg/xiaoyuzhou.svg" width="24" height="24" alt="Xiaoyuzhou" /> | `xiaoyuzhou` | 小宇宙播客 | Xiaoyuzhou | 国内 | `#25B4B0` | 小宇宙、小宇宙播客 |
| <img src="svg/weread.svg" width="24" height="24" alt="WeRead" /> | `weread` | 微信读书 (付费无限卡) | WeRead | 国内 | `#1B88EE` | 微信读书、无限卡 |
| <img src="svg/douban.svg" width="24" height="24" alt="Douban" /> | `douban` | 豆瓣 | Douban | 国内 | `#007722` | 豆瓣、Douban |
| <img src="svg/zhihu.svg" width="24" height="24" alt="Zhihu" /> | `zhihu` | 知乎 (盐选会员) | Zhihu | 国内 | `#0084FF` | 知乎、知乎盐选、盐选会员 |
| <img src="svg/fanqie.svg" width="24" height="24" alt="Fanqie Novel" /> | `fanqie` | 番茄小说 | Fanqie Novel | 国内 | `#FF4F00` | 番茄小说、番茄畅听 |
| <img src="svg/dedao.svg" width="24" height="24" alt="Dedao" /> | `dedao` | 得到 (听书VIP) | Dedao | 国内 | `#FF6B00` | 得到、得到听书 |

### 社交与游戏订阅（31）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/steam.svg" width="24" height="24" alt="Steam" /> | `steam` | Steam | Steam | 全球 | `#00ADEE` | Steam |
| <img src="svg/playstation.svg" width="24" height="24" alt="PlayStation" /> | `playstation` | PlayStation (PSN) | PlayStation | 全球 | `#003791` | PlayStation、PSN、PS5 |
| <img src="svg/playstation-plus.svg" width="24" height="24" alt="PlayStation Plus" /> | `playstation-plus` | PlayStation Plus (PS+) | PlayStation Plus | 全球 | `#FDC100` | PS Plus、PS+、二档会员、三档会员 |
| <img src="svg/xbox.svg" width="24" height="24" alt="Xbox" /> | `xbox` | Xbox | Xbox | 全球 | `#107C10` | Xbox |
| <img src="svg/xbox-game-pass.svg" width="24" height="24" alt="Xbox Game Pass" /> | `xbox-game-pass` | Xbox Game Pass (XGP) | Xbox Game Pass | 全球 | `#107C10` | XGP、PC Game Pass、Xbox Game Pass |
| <img src="svg/nintendo-switch.svg" width="24" height="24" alt="Nintendo Switch" /> | `nintendo-switch` | Nintendo Switch Online | Nintendo Switch | 全球 | `#E60012` | Nintendo Switch、NSO、任天堂会员、Switch |
| <img src="svg/epic-games.svg" width="24" height="24" alt="Epic Games" /> | `epic-games` | Epic Games | Epic Games | 全球 | `#313131` | Epic Games、Epic |
| <img src="svg/ea.svg" width="24" height="24" alt="EA Play" /> | `ea` | EA Play | EA Play | 全球 | `#FF4747` | EA、EA Play |
| <img src="svg/ubisoft.svg" width="24" height="24" alt="Ubisoft+" /> | `ubisoft` | 育碧 (Ubisoft+) | Ubisoft+ | 全球 | `#111111` | 育碧、Ubisoft、Ubisoft+ |
| <img src="svg/blizzard.svg" width="24" height="24" alt="Blizzard Battle.net" /> | `blizzard` | 暴雪战网 (魔兽世界月卡) | Blizzard Battle.net | 全球 | `#009AE4` | 暴雪、战网、魔兽世界、月卡 |
| <img src="svg/riot-games.svg" width="24" height="24" alt="Riot Games" /> | `riot-games` | 拳头游戏 (Riot Games) | Riot Games | 全球 | `#D32936` | 拳头、英雄联盟、无畏契约、Riot Games |
| <img src="svg/discord.svg" width="24" height="24" alt="Discord" /> | `discord` | Discord (Nitro) | Discord | 全球 | `#5865F2` | Discord、Discord Nitro、Nitro |
| <img src="svg/telegram.svg" width="24" height="24" alt="Telegram" /> | `telegram` | Telegram Premium | Telegram | 全球 | `#26A5E4` | Telegram、Telegram Premium、TG会员 |
| <img src="svg/x.svg" width="24" height="24" alt="X (Twitter)" /> | `x` | X Premium (Twitter) | X (Twitter) | 全球 | `#111111` | X、Twitter、X Premium、推特 |
| <img src="svg/instagram.svg" width="24" height="24" alt="Instagram" /> | `instagram` | Instagram | Instagram | 全球 | `#E4405F` | Instagram、IG |
| <img src="svg/whatsapp.svg" width="24" height="24" alt="WhatsApp" /> | `whatsapp` | WhatsApp | WhatsApp | 全球 | `#25D366` | WhatsApp |
| <img src="svg/threads.svg" width="24" height="24" alt="Threads" /> | `threads` | Threads | Threads | 全球 | `#111111` | Threads |
| <img src="svg/meta.svg" width="24" height="24" alt="Meta" /> | `meta` | Meta | Meta | 全球 | `#0081FB` | Meta、Facebook |
| <img src="svg/linkedin.svg" width="24" height="24" alt="LinkedIn" /> | `linkedin` | 领英 (LinkedIn Premium) | LinkedIn | 全球 | `#0A66C2` | LinkedIn、领英、LinkedIn Premium |
| <img src="svg/reddit.svg" width="24" height="24" alt="Reddit" /> | `reddit` | Reddit | Reddit | 全球 | `#FF4500` | Reddit |
| <img src="svg/wechat.svg" width="24" height="24" alt="WeChat" /> | `wechat` | 微信 (WeChat) | WeChat | 国内 | `#07C160` | 微信、WeChat |
| <img src="svg/wechat-mini-program.svg" width="24" height="24" alt="WeChat Mini Program" /> | `wechat-mini-program` | 微信小程序 | WeChat Mini Program | 国内 | `#07C160` | 小程序、微信小程序 |
| <img src="svg/qq.svg" width="24" height="24" alt="Tencent QQ" /> | `qq` | 腾讯 QQ (超级会员) | Tencent QQ | 国内 | `#12B7F5` | QQ、QQ会员、QQ超级会员、SVIP |
| <img src="svg/xiaohongshu.svg" width="24" height="24" alt="Xiaohongshu (RED)" /> | `xiaohongshu` | 小红书 | Xiaohongshu (RED) | 国内 | `#FF2442` | 小红书、RED、rednote |
| <img src="svg/douyin.svg" width="24" height="24" alt="Douyin / TikTok" /> | `douyin` | 抖音 (TikTok) | Douyin / TikTok | 国内 | `#111111` | 抖音、TikTok、抖音直播 |
| <img src="svg/kuaishou.svg" width="24" height="24" alt="Kuaishou" /> | `kuaishou` | 快手 | Kuaishou | 国内 | `#FF4906` | 快手、Kuaishou |
| <img src="svg/weibo.svg" width="24" height="24" alt="Sina Weibo" /> | `weibo` | 新浪微博 (会员) | Sina Weibo | 国内 | `#E6162D` | 微博、新浪微博、微博会员、Weibo |
| <img src="svg/honor-of-kings.svg" width="24" height="24" alt="Honor of Kings" /> | `honor-of-kings` | 王者荣耀 | Honor of Kings | 国内 | `#F5A623` | 王者荣耀、战令 |
| <img src="svg/mihoyo.svg" width="24" height="24" alt="miHoYo" /> | `mihoyo` | 米哈游 (miHoYo) | miHoYo | 国内 | `#0087E0` | 米哈游、miHoYo、崩坏星穹铁道、绝区零 |
| <img src="svg/genshin-impact.svg" width="24" height="24" alt="Genshin Impact" /> | `genshin-impact` | 原神 (空月祝福) | Genshin Impact | 国内 | `#0087E0` | 原神、空月祝福、小月卡、珍珠纪行 |
| <img src="svg/taptap.svg" width="24" height="24" alt="TapTap" /> | `taptap` | TapTap | TapTap | 国内 | `#00CCCC` | TapTap |

### 银行、支付与金融（33）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/alipay.svg" width="24" height="24" alt="Alipay" /> | `alipay` | 支付宝 (Alipay) | Alipay | 国内 | `#1677FF` | 支付宝、花呗、借呗、余额宝 |
| <img src="svg/wechat-pay.svg" width="24" height="24" alt="WeChat Pay" /> | `wechat-pay` | 微信支付 | WeChat Pay | 国内 | `#07C160` | 微信支付、零钱通、WeChat Pay |
| <img src="svg/unionpay.svg" width="24" height="24" alt="UnionPay" /> | `unionpay` | 中国银联 / 云闪付 | UnionPay | 国内 | `#00447C` | 银联、云闪付、UnionPay |
| <img src="svg/visa.svg" width="24" height="24" alt="Visa" /> | `visa` | Visa | Visa | 全球 | `#1A1F71` | Visa |
| <img src="svg/mastercard.svg" width="24" height="24" alt="Mastercard" /> | `mastercard` | 万事达 (Mastercard) | Mastercard | 全球 | `#EB001B` | Mastercard、万事达 |
| <img src="svg/american-express.svg" width="24" height="24" alt="American Express" /> | `american-express` | 美国运通 (Amex) | American Express | 全球 | `#006FCF` | American Express、运通、Amex |
| <img src="svg/apple-pay.svg" width="24" height="24" alt="Apple Pay" /> | `apple-pay` | Apple Pay | Apple Pay | 全球 | `#111111` | Apple Pay |
| <img src="svg/google-pay.svg" width="24" height="24" alt="Google Pay" /> | `google-pay` | Google Pay | Google Pay | 全球 | `#4285F4` | Google Pay |
| <img src="svg/cmbchina.svg" width="24" height="24" alt="China Merchants Bank" /> | `cmbchina` | 招商银行 | China Merchants Bank | 国内 | `#E50113` | 招商银行、招行、掌上生活、CMB |
| <img src="svg/icbc.svg" width="24" height="24" alt="ICBC" /> | `icbc` | 中国工商银行 | ICBC | 国内 | `#CF0106` | 工商银行、工行、ICBC |
| <img src="svg/ccb.svg" width="24" height="24" alt="China Construction Bank" /> | `ccb` | 中国建设银行 | China Construction Bank | 国内 | `#06569F` | 建设银行、建行、CCB |
| <img src="svg/abchina.svg" width="24" height="24" alt="Agricultural Bank of China" /> | `abchina` | 中国农业银行 | Agricultural Bank of China | 国内 | `#009882` | 农业银行、农行、ABC |
| <img src="svg/boc.svg" width="24" height="24" alt="Bank of China" /> | `boc` | 中国银行 | Bank of China | 国内 | `#B81C22` | 中国银行、中行、BOC |
| <img src="svg/bankcomm.svg" width="24" height="24" alt="Bank of Communications" /> | `bankcomm` | 交通银行 | Bank of Communications | 国内 | `#00367A` | 交通银行、交行、买单吧、BOCOM |
| <img src="svg/psbc.svg" width="24" height="24" alt="Postal Savings Bank of China" /> | `psbc` | 中国邮政储蓄银行 | Postal Savings Bank of China | 国内 | `#118A3F` | 邮储银行、邮政银行、PSBC |
| <img src="svg/citicbank.svg" width="24" height="24" alt="China CITIC Bank" /> | `citicbank` | 中信银行 | China CITIC Bank | 国内 | `#D7000F` | 中信银行、动卡空间、CITIC |
| <img src="svg/cebbank.svg" width="24" height="24" alt="China Everbright Bank" /> | `cebbank` | 中国光大银行 | China Everbright Bank | 国内 | `#6B1785` | 光大银行、阳光惠生活、CEB |
| <img src="svg/cmbc.svg" width="24" height="24" alt="China Minsheng Bank" /> | `cmbc` | 中国民生银行 | China Minsheng Bank | 国内 | `#006CA9` | 民生银行、CMBC |
| <img src="svg/pingan.svg" width="24" height="24" alt="Ping An Bank" /> | `pingan` | 平安银行 | Ping An Bank | 国内 | `#EC681B` | 平安银行、平安口袋银行、平安保险、PingAn |
| <img src="svg/spdb.svg" width="24" height="24" alt="Shanghai Pudong Development Bank" /> | `spdb` | 浦发银行 | Shanghai Pudong Development Bank | 国内 | `#012882` | 浦发银行、浦大喜奔、SPDB |
| <img src="svg/cib.svg" width="24" height="24" alt="Industrial Bank" /> | `cib` | 兴业银行 | Industrial Bank | 国内 | `#004785` | 兴业银行、好兴动、CIB |
| <img src="svg/cgbchina.svg" width="24" height="24" alt="China Guangfa Bank" /> | `cgbchina` | 广发银行 | China Guangfa Bank | 国内 | `#BD0016` | 广发银行、发现精彩、CGB |
| <img src="svg/hxb.svg" width="24" height="24" alt="Hua Xia Bank" /> | `hxb` | 华夏银行 | Hua Xia Bank | 国内 | `#D80C18` | 华夏银行、HXB |
| <img src="svg/bankofbeijing.svg" width="24" height="24" alt="Bank of Beijing" /> | `bankofbeijing` | 北京银行 | Bank of Beijing | 国内 | `#E50012` | 北京银行 |
| <img src="svg/bosc.svg" width="24" height="24" alt="Bank of Shanghai" /> | `bosc` | 上海银行 | Bank of Shanghai | 国内 | `#0F469B` | 上海银行 |
| <img src="svg/nbcb.svg" width="24" height="24" alt="Bank of Ningbo" /> | `nbcb` | 宁波银行 | Bank of Ningbo | 国内 | `#F2933B` | 宁波银行 |
| <img src="svg/jsbchina.svg" width="24" height="24" alt="Bank of Jiangsu" /> | `jsbchina` | 江苏银行 | Bank of Jiangsu | 国内 | `#005BAC` | 江苏银行 |
| <img src="svg/czbank.svg" width="24" height="24" alt="China Zheshang Bank" /> | `czbank` | 浙商银行 | China Zheshang Bank | 国内 | `#E60012` | 浙商银行 |
| <img src="svg/hsbc.svg" width="24" height="24" alt="HSBC" /> | `hsbc` | 汇丰银行 (HSBC) | HSBC | 全球 | `#DB0011` | 汇丰、汇丰银行、HSBC |
| <img src="svg/citibank.svg" width="24" height="24" alt="Citibank" /> | `citibank` | 花旗银行 (Citibank) | Citibank | 全球 | `#022E72` | 花旗、花旗银行、Citi |
| <img src="svg/bank-of-america.svg" width="24" height="24" alt="Bank of America" /> | `bank-of-america` | 美国银行 (BOA) | Bank of America | 全球 | `#012169` | 美国银行、BOA、Bank of America |
| <img src="svg/tradingview.svg" width="24" height="24" alt="TradingView" /> | `tradingview` | TradingView | TradingView | 全球 | `#131722` | TradingView |
| <img src="svg/interactive-brokers.svg" width="24" height="24" alt="Interactive Brokers" /> | `interactive-brokers` | 盈透证券 (IBKR) | Interactive Brokers | 全球 | `#D81222` | 盈透、盈透证券、IBKR |

### 运营商、出行与生活缴费（16）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/china-mobile.svg" width="24" height="24" alt="China Mobile" /> | `china-mobile` | 中国移动 (话费/宽带) | China Mobile | 国内 | `#0085D0` | 中国移动、移动话费、移动宽带、10086 |
| <img src="svg/china-unicom.svg" width="24" height="24" alt="China Unicom" /> | `china-unicom` | 中国联通 (话费/宽带) | China Unicom | 国内 | `#E60012` | 中国联通、联通话费、联通宽带、10010 |
| <img src="svg/china-telecom.svg" width="24" height="24" alt="China Telecom" /> | `china-telecom` | 中国电信 (话费/宽带) | China Telecom | 国内 | `#005BAC` | 中国电信、电信话费、电信宽带、天翼 |
| <img src="svg/state-grid.svg" width="24" height="24" alt="State Grid" /> | `state-grid` | 国家电网 (网上国网/电费) | State Grid | 国内 | `#006F6B` | 国家电网、网上国网、电费、充电桩 |
| <img src="svg/china-railway.svg" width="24" height="24" alt="China Railway 12306" /> | `china-railway` | 铁路 12306 | China Railway 12306 | 国内 | `#DA251D` | 12306、中国铁路、高铁 |
| <img src="svg/didi.svg" width="24" height="24" alt="DiDi" /> | `didi` | 滴滴出行 | DiDi | 国内 | `#FF7E00` | 滴滴、滴滴出行、滴滴青桔 |
| <img src="svg/amap.svg" width="24" height="24" alt="Amap (Gaode)" /> | `amap` | 高德地图 (高德打车) | Amap (Gaode) | 国内 | `#0091FF` | 高德、高德地图、高德打车 |
| <img src="svg/sf-express.svg" width="24" height="24" alt="SF Express" /> | `sf-express` | 顺丰速运 | SF Express | 国内 | `#1E1E1E` | 顺丰、顺丰速运、SF |
| <img src="svg/cainiao.svg" width="24" height="24" alt="Cainiao" /> | `cainiao` | 菜鸟裹裹 | Cainiao | 国内 | `#0052D9` | 菜鸟、菜鸟裹裹 |
| <img src="svg/uber.svg" width="24" height="24" alt="Uber" /> | `uber` | Uber (Uber One) | Uber | 全球 | `#111111` | Uber、Uber One、Uber Eats |
| <img src="svg/airbnb.svg" width="24" height="24" alt="Airbnb" /> | `airbnb` | 爱彼迎 (Airbnb) | Airbnb | 全球 | `#FF5A5F` | Airbnb、爱彼迎 |
| <img src="svg/booking.svg" width="24" height="24" alt="Booking.com" /> | `booking` | 缤客 (Booking.com) | Booking.com | 全球 | `#003580` | Booking、Booking.com、缤客 |
| <img src="svg/air-china.svg" width="24" height="24" alt="Air China" /> | `air-china` | 中国国际航空 | Air China | 国内 | `#E60012` | 国航、中国国航、Air China |
| <img src="svg/china-eastern.svg" width="24" height="24" alt="China Eastern Airlines" /> | `china-eastern` | 中国东方航空 | China Eastern Airlines | 国内 | `#002B69` | 东航、东方航空 |
| <img src="svg/china-southern.svg" width="24" height="24" alt="China Southern Airlines" /> | `china-southern` | 中国南方航空 | China Southern Airlines | 国内 | `#008ACB` | 南航、南方航空 |
| <img src="svg/dongchedi.svg" width="24" height="24" alt="Dongchedi" /> | `dongchedi` | 懂车帝 | Dongchedi | 国内 | `#FFE100` | 懂车帝 |

### 餐饮、硬件与消费品牌（26）

| 预览 | Slug | 中文名称 | 英文名称 | 地区 | 品牌主色 | 匹配关键词 |
| :---: | :--- | :--- | :--- | :---: | :--- | :--- |
| <img src="svg/starbucks.svg" width="24" height="24" alt="Starbucks" /> | `starbucks` | 星巴克 (Starbucks) | Starbucks | 全球 | `#006241` | 星巴克、Starbucks、星享卡 |
| <img src="svg/luckin-coffee.svg" width="24" height="24" alt="Luckin Coffee" /> | `luckin-coffee` | 瑞幸咖啡 (Luckin) | Luckin Coffee | 国内 | `#0022AB` | 瑞幸、瑞幸咖啡、Luckin |
| <img src="svg/heytea.svg" width="24" height="24" alt="HEYTEA" /> | `heytea` | 喜茶 (HEYTEA) | HEYTEA | 国内 | `#1A1A1A` | 喜茶、HEYTEA |
| <img src="svg/mcdonalds.svg" width="24" height="24" alt="McDonald's" /> | `mcdonalds` | 麦当劳 (OH麦卡) | McDonald's | 全球 | `#FFBC0D` | 麦当劳、金拱门、OH麦卡 |
| <img src="svg/kfc.svg" width="24" height="24" alt="KFC" /> | `kfc` | 肯德基 (大神卡) | KFC | 全球 | `#F40027` | 肯德基、KFC、大神卡 |
| <img src="svg/pizza-hut.svg" width="24" height="24" alt="Pizza Hut" /> | `pizza-hut` | 必胜客 | Pizza Hut | 全球 | `#EE3A43` | 必胜客、Pizza Hut |
| <img src="svg/burger-king.svg" width="24" height="24" alt="Burger King" /> | `burger-king` | 汉堡王 | Burger King | 全球 | `#D62300` | 汉堡王、Burger King |
| <img src="svg/huawei.svg" width="24" height="24" alt="Huawei" /> | `huawei` | 华为 (华为云空间) | Huawei | 国内 | `#CF0A2C` | 华为、Huawei、华为云空间、鸿蒙 |
| <img src="svg/xiaomi.svg" width="24" height="24" alt="Xiaomi" /> | `xiaomi` | 小米 (小米云服务) | Xiaomi | 国内 | `#FF6900` | 小米、米家、小米云服务、Xiaomi |
| <img src="svg/oppo.svg" width="24" height="24" alt="OPPO" /> | `oppo` | OPPO (欢太云) | OPPO | 国内 | `#008A5E` | OPPO、欢太 |
| <img src="svg/vivo.svg" width="24" height="24" alt="vivo" /> | `vivo` | vivo | vivo | 国内 | `#415FFF` | vivo |
| <img src="svg/oneplus.svg" width="24" height="24" alt="OnePlus" /> | `oneplus` | 一加 (OnePlus) | OnePlus | 国内 | `#F5010C` | 一加、OnePlus |
| <img src="svg/honor.svg" width="24" height="24" alt="HONOR" /> | `honor` | 荣耀 (HONOR) | HONOR | 国内 | `#000000` | 荣耀、HONOR |
| <img src="svg/dji.svg" width="24" height="24" alt="DJI" /> | `dji` | 大疆 (DJI Care) | DJI | 国内 | `#111111` | 大疆、DJI、DJI Care |
| <img src="svg/lenovo.svg" width="24" height="24" alt="Lenovo" /> | `lenovo` | 联想 (Lenovo) | Lenovo | 国内 | `#E2231A` | 联想、Lenovo |
| <img src="svg/sony.svg" width="24" height="24" alt="Sony" /> | `sony` | 索尼 (Sony) | Sony | 全球 | `#111111` | 索尼、Sony |
| <img src="svg/nikon.svg" width="24" height="24" alt="Nikon" /> | `nikon` | 尼康 (Nikon) | Nikon | 全球 | `#F6D300` | 尼康、Nikon |
| <img src="svg/byd.svg" width="24" height="24" alt="BYD" /> | `byd` | 比亚迪 (BYD) | BYD | 国内 | `#C9151E` | 比亚迪、BYD |
| <img src="svg/nio.svg" width="24" height="24" alt="NIO" /> | `nio` | 蔚来 (BaaS电池租用) | NIO | 国内 | `#00B5E2` | 蔚来、NIO、BaaS |
| <img src="svg/xpeng.svg" width="24" height="24" alt="XPeng" /> | `xpeng` | 小鹏汽车 | XPeng | 国内 | `#00A0E9` | 小鹏、小鹏汽车、XPeng |
| <img src="svg/li-auto.svg" width="24" height="24" alt="Li Auto" /> | `li-auto` | 理想汽车 | Li Auto | 国内 | `#00665E` | 理想、理想汽车、Li Auto |
| <img src="svg/tesla.svg" width="24" height="24" alt="Tesla" /> | `tesla` | 特斯拉 (高级车载娱乐) | Tesla | 全球 | `#CC0000` | 特斯拉、Tesla、超充 |
| <img src="svg/keep.svg" width="24" height="24" alt="Keep" /> | `keep` | Keep (会员) | Keep | 国内 | `#24C789` | Keep、Keep会员 |
| <img src="svg/strava.svg" width="24" height="24" alt="Strava" /> | `strava` | Strava | Strava | 全球 | `#FC4C02` | Strava |
| <img src="svg/nike.svg" width="24" height="24" alt="Nike" /> | `nike` | 耐克 (Nike) | Nike | 全球 | `#111111` | 耐克、Nike |
| <img src="svg/adidas.svg" width="24" height="24" alt="Adidas" /> | `adidas` | 阿迪达斯 (Adidas) | Adidas | 全球 | `#111111` | 阿迪达斯、Adidas |
