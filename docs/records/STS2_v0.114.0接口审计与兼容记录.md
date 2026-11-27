# STS2 v0.114.0 接口审计与四版本验证

2026-11-27。原版比较基线为 v0.113.0（16ac0fe3）和安装中的 v0.114.0（a7b9a9c0）。新版 DLL 和 release_info.json 已归档至工作区的 .tools/sts2_v114.0_original_refs，并记录 SHA-256。版本资料见 [Mega Crit 的 v0.114.0 测试版公告](https://store.steampowered.com/news/app/2868840/view/680768104678031363)。

## 接口变化及 MGR 影响

| 领域 | v0.114.0 变化 | MGR 核对结果 |
| --- | --- | --- |
| 卡牌升降级 | UpgradeInternal() 变为 UpgradeInternal(bool silent = false)，DowngradeInternal() 增加 downgradeAmount 参数，并新增 RemoveAllUpgradesInternal() 和 CardCmd.RemoveAllUpgrades(CardModel)。 | OnUpgrade() 保持原签名，MGR 的卡牌重载和命令调用通过编译。RitsuLib 0.6.16 已适配升降级补丁。 |
| 伤害和预览 | CreatureCmd 新增 GetDamageResultsPreview，并拆开预计算与扣血写入。Creature.LoseHpInternal 改用 HpLossResult 和 dryRun。Hard to Kill 的限制移动到生命损失修正阶段。 | MGR 调用的 CreatureCmd.Damage 重载仍可解析，攻击音符的 NAudioManager.PlayOneShot 补丁签名保持一致。伤害预览、特殊减伤和命中／格挡音效仍需要客户端观察。 |
| 联机 Blitz 遗物 | PickRelicAction 增加轮次参数，NetPickRelicAction 新增 roundIndex，支持联机分两轮选遗物。 | MGR 遗物池及卡面刷新使用的 RelicGrabBag.Populate 和 Player 遗物方法仍可解析。 |
| 装载与其他补丁 | 核对 ModManager.AssociateAssemblyWithMod、CombatStateTracker 的通知方法、假商人私有成员、CardModel 卡面入口及选牌补丁。 | v0.113.0 与 v0.114.0 使用同一 MGR 玩法源码分支。新载荷声明的 23 个补丁目标均以新版实际程序集按签名解析成功。 |

按公开／受保护类型及其成员的完整签名统计，比较结果旧侧独有 57 项、新侧独有 280 项，包含原版卡牌及内部实现相关类型。签名变化会在两侧各计一次。

## 构建及验证

- 构建目标为 v0.107.1、v0.111.0、v0.113.0、v0.114.0。四套引用分别绑定对应原版程序集和 RitsuLib 0.6.16 变体。MGR 最低游戏版本仍为 v0.107.1，最低 RitsuLib 升至 0.6.16。官方依赖包的四套变体和共享程序集全部通过 manifest 哈希核对。见 [RitsuLib 0.6.16 发布说明](https://github.com/BAKAOLC/STS2-RitsuLib/releases/tag/v0.6.16)。
- 四份原生载荷和稳定 Loader 的 Release 编译均为 0 警告、0 错误。内容登记校验通过。四份载荷的 STS2 或 RitsuLib 直接成员引用依次为 678、680、680、680 个，Loader 的 4 个原版成员引用也在四个目标上全部可解析。
- 使用已验证的共享 PCK 在 .artifacts/MGRMod-v114-validation 生成八文件验证包，合计 151076249 字节。四份 DLL 与变体 manifest 哈希一致，本地 ZIP 校验通过。以本机新版游戏数据调用 Loader 版本选择，确认选择 lib/0.114.0/MGRMod.dll 并通过 Loader 的 SHA-256 校验。
- 工坊准备脚本和本地 ZIP 清单均包含第四份载荷。四版本包已随 WORK-20261127-03 发布至 Steam 创意工坊 3784531815。真实客户端的启动与注册、音符结算、伤害预览、音效及联机抽查待完成。
