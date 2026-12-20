# AWS GPU 识别服务器（最小版）

家里电脑关机时，手机改用 AWS 上的 GPU 机器识别。只走 Tailscale，不对公网开任何端口；音频只在内存里处理，不落盘。

## 会花多少钱
- g4dn.xlarge（T4 GPU，俄亥俄 us-east-2）开机时约 0.53 美元/小时，关机时只收硬盘钱（40 GB 约 3.2 美元/月）。
- 三道防烧钱：30 分钟没人识别自动关机；不管怎样开机满 4 小时强制关机（每 10 分钟检查一次）；首次开机 60 分钟内没装好也自动关机。
- 另有 Secrets Manager 一个密钥约 0.4 美元/月。

## 第一次部署（约 40–60 分钟，大部分在等）
1. **Tailscale 密钥**：Tailscale 管理后台 → Settings → Keys → Generate auth key（不勾 Reusable，有效期 1 天）。
2. **一键部署**：AWS 控制台右上角选 **Ohio (us-east-2)** → 搜 CloudFormation → Create stack → With new resources → Upload a template file → 选 `cloud/aws/saykey-gpu.yaml` → Stack name 填 `saykey-gpu` → TailscaleAuthKey 粘第 1 步的密钥，其余不改 → 一路 Next → 最后一页勾选 “I acknowledge that AWS CloudFormation might create IAM resources” → Submit。
3. 等 Stack 状态变成 **CREATE_COMPLETE**（约 3–5 分钟），再等约 10 分钟让机器装显卡驱动并自动重启。Tailscale 后台出现 `saykey-aws` 并在线即可。
4. **从家里电脑上传并安装**：在家里电脑 PowerShell 运行（会在仓库旁边新建一个 `saykey-aws` 文件夹，不影响当前开发文件夹）：
   ```powershell
   cd C:\Users\YaoHa\GeminiShare\projects\saykey-ios-keyboard
   git fetch origin claude/project-thread-gqo4yi
   git worktree add ..\saykey-aws FETCH_HEAD
   ..\saykey-aws\cloud\aws\push-from-pc.ps1
   ```
   第一次连接时 Tailscale 可能弹浏览器让你确认一下。最后会打印「地址」和「配对码」。
5. **手机**：SayKey Lab →「连接识别服务」选「AWS 云端」→ 填地址和配对码 → 保存并检查连接。手机要开着 Tailscale。
6. **测速**：在任意 App 里说一段话，看停录到上屏是否 ≤ 3 秒。

## 平时怎么用
- 开机：AWS 控制台 → EC2 → Instances → 选 `saykey-gpu` → Instance state → Start，等 3–5 分钟。
- 手机在 Lab 里切到「AWS 云端」。家里电脑恢复后切回「家里电脑」。
- 不用管关机：30 分钟没人用自动关，最多开 4 小时。

## 不想要了
CloudFormation → 选 `saykey-gpu` → Delete，机器、硬盘、开关全部删除，不再收费。

## 以后补（还没做）
- App 里的「开机」按钮（模板里已经有开关接口，输出项 PowerSwitchUrl）。
- 家里电脑连不上时键盘自动改用 AWS。
- 云端暂时没有 LLM 润色（家里电脑上的 Ollama 润色），识别和规则清理照常。
