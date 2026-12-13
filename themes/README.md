# 哈基米主题库

在 [Windows 安装版](https://github.com/jiahaomax/hajimi_setup/releases/latest) 点「换主题 → GitHub 主题库」，可直接查看介绍、预览日夜效果、下载并试用。不需要登录 GitHub。也可以在下方的主题目录里下载单个 `.hajimitheme`，在软件内选择「从文件预览」。

## 添加或更新主题

每套主题用一个独立文件夹。可直接参照[水豚泡汤](capybara/)准备文件。

```text
themes/
  capybara/
    Hajimi-capybara-1.0.0.hajimitheme
    README.md
    images/
      01-home.png
      02-day.jpg
      03-night.jpg
    thumbnail.jpg
```

1. 在 `themes/` 下创建文件夹。放入一个不超过 24 MiB 的 `.hajimitheme` 文件。更新时替换原包，避免在同一文件夹保留两版。
2. 在该文件夹的 `README.md` 里写标题、单独一行「开发者：你的名字」和介绍正文。正文用纯文本，不超过 1,200 字。客户端将显示开发者、介绍和最后更新时间。
3. 把介绍图放入 `images/`，按文件名顺序显示。建议用 `01-`、`02-` 编号。支持小写扩展名 `.jpg`、`.jpeg` 和 `.png`，最多 6 张，每张不超过 4 MiB。图片宽 240 至 4096 像素，高 135 至 4096 像素，最多 1200 万像素。目录和图片名称可用中文、英文、数字、连字符和下划线。
4. 提交到 `main` 后等[自动更新任务](https://github.com/jiahaomax/hajimi_setup/actions/workflows/theme-catalog.yml)完成，回到客户端点「刷新目录」。只修改介绍或配图也会触发更新。任务根据主题包的日间图更新 `thumbnail.jpg`，并生成 `themes/catalog.json`。这两个文件由仓库维护，无需手动上传。删除主题时删除对应文件夹即可。
