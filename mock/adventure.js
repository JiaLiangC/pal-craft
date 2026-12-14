function journal() {
  const start = v.page || 0;
  return (
    group(
      btn(
        "较新",
        update(() => (v.page = Math.max(start - 4, 0))),
      ),
      "第 " + (start / 4 + 1) + " 页",
      btn(
        "较早",
        update(() => {
          if (start + 4 < S.logs.length) v.page = start + 4;
        }),
      ),
      btn("免打扰 · " + S.dnd, "E06", "gear"),
      btn("收起", back),
    ) +
    pane(
      "第 " + S.day + " 天  /  最近 30 条",
      S.logs
        .slice(start, start + 4)
        .map((a, i) =>
          row(
            html(a.msg),
            petGo(a.id, a.to, { event: a.msg }),
            a.to === "E04" ? "追踪所在位置" : "查看与处理",
            S.pets[a.id].art,
          ),
        )
        .join(""),
    ) +
    group(
      btn("模拟遇袭", () => {
        S.me = 5;
        go("E08");
      }),
      btn("模拟死亡", () => {
        S.me = 2;
        S.pets[2].dead = true;
        S.pets[2].hp = 0;
        S.pets[2].status = "倒下";
        S.revive = 0;
        log("死因 · 饿死", "E05");
        render();
      }),
      btn("复活记录", "E05"),
    )
  );
}
function interact(action) {
  if (!p.bondDay || p.bondDay !== S.day) {
    p.bondDay = S.day;
    p.trust = Math.min(p.trust + 1, 100);
  }
  p.notes.unshift("第 " + S.day + " 天 · " + action);
  done(action + " · " + (p.art === "pigman" ? "猪知道。" : "它靠近了你。"));
}
const traits = ["安静", "活泼", "谨慎", "独立"];
function lost() {
  const a = S.pets[2],
    cost = { 木头: 12, 石头: 9, 绳子: 2, 噩梦燃料: 1, 草: 4 };
  return split(
    hero(
      html(a.name) + " · 兔人",
      a.art,
      "第 35 天 · 饿死 · 货物与装备落在原地",
    ) + btn("追踪死亡地点", petGo(2, "E04", { event: "死亡地点" })),
    pane(
      "复活档案",
      S.revive === 2
        ? big("查看球袋", petGo(2, "C02"))
        : S.revive === 1
          ? note("已付款，剩余 0.4 天。离开后进度保留。") +
            group(big("快进到可领取", set("revive", 3)), btn("离开", home))
          : S.revive === 3
            ? big("领回专属球", () => {
                a.dead = false;
                a.hp = a.max / 2;
                a.inBall = true;
                a.status = "球内";
                a.zone = -1;
                a.cargo = 0;
                S.revive = 2;
                S.me = 2;
                done("领回成功", "C02");
              })
            : costs(cost) +
              group(
                big("开始复活", () =>
                  confirmDo("确认支付", costs(cost), () =>
                    spending(cost, () => {
                      S.revive = 1;
                      done("复活中", "E05");
                    }),
                  ),
                ),
                btn("查材料", "D01"),
              ),
    ) + btn("查看离队记录", "I03"),
  );
}
Object.assign(pages, {
  E01: () => {
    const a = S.pets[5];
    return split(
      who(a) + btn("查看战备", "E02", "guard"),
      pane(
        "黑牙 · 战斗指令",
        grid(
          ["护主", "守点", "护送", "集火", "全员撤退"]
            .map((k) =>
              btn(
                k,
                update(() => {
                  v.action = k;
                  v.aim = null;
                }),
                "guard",
                "",
                k === v.action ? "active" : "",
              ),
            )
            .join(""),
        ) + pick(S, "stance", ["常规", "稳妥"]),
      ) +
        pane(
          "目标",
          pick(
            v,
            "aim",
            {
              守点: ["基地", ...S.zones.filter((z) => z.bound).map(zoneName)],
              护送: ["大壮", "自动接应"],
              集火: ["猎犬首领", "蜘蛛"],
            }[v.action] || ["主人"],
          ) +
            group(
              big("确认指令", () => {
                a.status = (v.action || "护主") + " · " + (v.aim || "主人");
                S.me = 5;
                done(a.status, "E08");
              }),
              btn(
                "停止追击",
                update(() => (a.status = "回到主人身边")),
              ),
              btn("取消", back),
            ),
        ),
    );
  },
  E02: () =>
    split(
      hero("营地战备", "guard", S.mode + " · 储备 8 份") +
        pair(
          "预计每日消耗",
          { 休整: 0, 常规: 2, 加强: 3, 全面动员: 5 }[S.mode] + " 份",
        ),
      pane(
        "选择全营制度",
        ["休整", "常规", "加强", "全面动员"]
          .map((a, i) =>
            row(
              a,
              () =>
                confirmDo(
                  "切换战备",
                  a +
                    " · " +
                    [
                      "停止主动出勤",
                      "普通消耗",
                      "1.5 倍消耗",
                      "2.5 倍消耗，会累积疲劳",
                    ][i],
                  () => {
                    S.mode = a;
                    done("已调整", "E02");
                  },
                ),
              ["不主动出勤", "每天约 2 份", "每天约 3 份", "每天约 5 份"][i],
              "guard",
              S.mode === a,
              !S.owner ? "仅基地主人" : "",
            ),
          )
          .join(""),
      ) +
        group(
          btn("补给仓", "D01"),
          btn(S.escort ? "解除护送" : "黑牙优先护送", set("escort", !S.escort)),
          btn("战斗指令", "E01"),
        ),
    ),
  E03: journal,
  E04: () =>
    split(
      pane(
        "跟踪目标",
        grid(
          S.pets
            .map((a) =>
              btn(
                html(a.name),
                () => {
                  pickPet(a.id);
                  v.event = null;
                  render();
                },
                a.art,
                "",
                a === p ? "active" : "",
              ),
            )
            .join(""),
        ),
      ),
      pane(
        v.event?.includes("死亡")
          ? "倒下的位置"
          : html(p.name) + " · " + p.status,
        mapView(false) +
          note(
            v.cancel
              ? "已停止追踪"
              : "西北 12.5 格 · " +
                  (v.event?.includes("死亡")
                    ? "固定标记死亡位置"
                    : "上次定位，靠近后刷新"),
          ) +
          group(
            btn(
              "刷新",
              update(() => (v.cancel = false), "已更新"),
            ),
            btn(
              "停止追踪",
              update(() => (v.cancel = true)),
            ),
            btn("显示半径", "B11"),
            btn("伙伴详情", "C03"),
          ),
      ),
    ),
  E05: lost,
  E06: () =>
    split(
      who() +
        group(
          ...[
            "摸摸",
            "安抚",
            "夸奖",
            "检查伤势",
            "一起休息",
            "呼唤",
            "拍肩",
          ].map((a) => btn(a, () => interact(a))),
        ),
      pane(
        "免打扰 · " + S.dnd,
        pick(S, "dnd", ["正常", "仅紧急", "全部静默"]) +
          pick(S, "period", ["到天亮", "一个游戏日", "手动关闭"]) +
          pick(S, "habit", ["安静", "自然", "活跃"]) +
          note(
            S.dnd === "全部静默"
              ? "危险也只记日志，仍会自动救援。"
              : "忽略邀请不扣信赖，关闭后不补发。",
          ) +
          group(
            btn(
              p.quiet ? "取消单只静默" : "仅本只免打扰",
              update(() => (p.quiet = !p.quiet)),
            ),
            btn(
              "恢复默认",
              update(() => {
                S.dnd = "正常";
                S.habit = "自然";
              }),
            ),
          ),
      ) + group(btn("主动邀约", "E09"), btn("关系与回忆", "E07")),
    ),
  E07: () =>
    split(
      who() +
        metric("信赖", p.trust, 100) +
        pair("性格", traits[p.id % 4]) +
        note("信赖达到 90 时解锁纪念插画。"),
      pane(
        "共同经历",
        lines(...p.notes.map(html)) +
          group(
            btn("看纪念插画", () => popup("灰松营地的第一天", scene())),
            btn("查看喜好", "A04"),
            btn("阿福和大壮一起派工", "B09"),
            btn("调整住所", "I02"),
          ),
      ) +
        pane(
          "工作记忆",
          note(p.memory || "尚未记住安排") +
            group(
              btn(
                "记住这套安排",
                update(() => (p.memory = p.duty + " · " + place(p))),
              ),
              btn("更改", "B01"),
              btn(
                "忘记",
                update(() => (p.memory = null)),
              ),
            ),
        ),
    ),
  E08: () => {
    const pet = S.pets[5];
    return split(
      who(pet) +
        group(
          btn("模拟受击", () => {
            pet.hp = Math.max(5, pet.hp - 36);
            pet.status = pet.hp < 53 ? "正在撤退" : "交战中";
            log("遭到猎犬攻击，生命 " + pet.hp, "E04", 5);
            render();
          }),
          btn(
            "急救",
            update(() => {
              pet.hp = Math.min(150, pet.hp + 55);
              pet.status = pet.hp >= 98 ? "脱战休整" : "恢复中";
            }),
          ),
        ),
      pane(
        "黑牙 · 交战反馈",
        note(
          "生命不足 35% 主动撤退。回到安全位置且生命达到 65% 才可重新接战。",
        ) +
          group(
            btn("战吼 6秒", "G09"),
            btn("减速 3秒", "G09"),
            btn("查看补给", "D01"),
            btn(
              "立即撤回",
              update(() => (pet.status = "撤回途中")),
            ),
            btn(
              "回家休养",
              update(() => (pet.status = "回家休息")),
            ),
            btn("查看战况", petGo(5, "F02", { mode: "战斗" })),
            btn("日志", "E03"),
          ),
      ),
    );
  },
  E09: () =>
    split(
      hero(
        html(p.name),
        p.art,
        p.quiet || S.dnd !== "正常" || S.habit === "安静"
          ? "正在免打扰，伙伴自行休息"
          : "它望向你，等你回应。",
      ),
      pane(
        "营地偶遇",
        S.dnd !== "正常" || p.quiet || S.habit === "安静"
          ? btn("更改静默设置", "E06")
          : row(
              {
                pigman: "够直吧？",
                hound: "雷声过后，黑牙靠在脚边。",
                beefalo: "大壮侧过身，想松一松驮带。",
              }[p.art] || "伙伴走到了身边",
              () => {
                interact("回应邀请");
                go("E07");
              },
              p.art === "pigman"
                ? "拍肩"
                : p.art === "beefalo"
                  ? "松驮带"
                  : "安抚",
              p.art,
            ),
      ) +
        group(
          ...[0, 1, 5].map((i) => btn(S.pets[i].species, () => pickPet(i))),
          btn("走开", back),
        ),
    ),
});
function statsPanel(rows) {
  return rows.map(([t, n]) => pair(t, n)).join("");
}
Object.assign(pages, {
  F01: () =>
    pane(
      "灰松营地 · 第 " + S.day + " 天　　本周 A / 历史最高 S",
      grid(
        ["生产 S", "物流 B", "满意度 A", "防御 B", "储备 S", "育种 C"]
          .map((x, i) =>
            btn(
              x,
              () => go("F06", { topic: x }),
              ["chop", "haul", "heart", "guard", "cargo", "egg"][i],
            ),
          )
          .join(""),
        3,
      ) +
        row(
          S.delivered ? "北林已恢复交货" : "北林连续两天满仓",
          () => go("D08", { fromReport: true }),
          "物流等待时间最长 · 检查收货箱",
          "alert",
        ),
    ) +
    grid(
      [0, 1, 5, 7]
        .map((i, j) =>
          row(
            html(S.pets[i].name),
            petGo(i, "F02"),
            ["生产冠军", "运输冠军", "战斗冠军", "最佳新人"][j],
            S.pets[i].art,
          ),
        )
        .join(""),
    ) +
    group(
      btn("新纪录与组合", "F04"),
      btn("与上周对比", "F06"),
      btn("七天账本", "F03"),
      btn("经营事件", "F05"),
    ),
  F02: () =>
    split(
      who(),
      pane(
        "历史最高 S · 当前 A",
        pick(v, "mode", ["工作", "战斗"]) +
          statsPanel(
            v.mode === "战斗"
              ? [
                  ["有效伤害", "3860"],
                  ["承伤", "620"],
                  ["保护主人", "3 次"],
                  ["技能触发", "8 次"],
                ]
              : [
                  ["采集", "86 根，含额外 12"],
                  ["实际入库", "74 根"],
                  ["剩余", "12 根"],
                  ["赶路", "2 分钟"],
                ],
          ) +
          group(
            btn("换装前后", "F06"),
            btn("工具收益", "C05"),
            btn("词条状态", "C04"),
            btn("看合作", "F04"),
            btn("安排运输", "B09"),
            btn("查堵点", "D08"),
            btn("战况", "E08"),
          ),
      ),
    ),
  F03: () =>
    pane(
      "七天账本 · " + (v.total ? "合计" : "第 " + (v.day || S.day) + " 天"),
      group(
        btn(
          "前一天",
          update(() => (v.day = Math.max(S.day - 6, (v.day || S.day) - 1))),
        ),
        btn(
          "后一天",
          update(() => (v.day = Math.min(S.day, (v.day || S.day) + 1))),
        ),
        btn(
          "七天合计",
          update(() => (v.total = !v.total)),
        ),
      ) +
        pick(v, "kind", ["收入", "支出", "净变化"]) +
        ["木头", "石头", "食物", "战备"]
          .map((a, i) => {
            const n = (v.day || S.day) - 29;
            const inc = v.total
                ? [426, 218, 86, 24][i]
                : [50 + n, 18 + n, 8 + n, 2 + n][i],
              out = v.total
                ? [310, 150, 72, 19][i]
                : [38 + n, 14 + n, 6 + n, n][i];
            return row(
              a +
                "　" +
                (v.kind === "支出"
                  ? out
                  : v.kind === "净变化"
                    ? inc - out
                    : inc),
              i === 3 ? "E02" : "D01",
              "核查来源与库存",
              ["chop", "mine", "ration", "guard"][i],
            );
          })
          .join(""),
    ),
  F04: () => {
    const set = [
        "物种",
        "形态",
        "词条",
        "觉醒",
        "搭档",
        "布局",
        "料理",
        "称号",
      ],
      labels = [
        "猪人",
        "林场领班",
        "手脚麻利",
        "熟练伐木",
        "黄金伐木队",
        "恒温休养区",
        "火龙果派",
        "金牌运输员",
      ];
    const i = Math.max(0, set.indexOf(v.kind));
    return (
      pick(v, "kind", set) +
      split(
        hero(
          labels[i],
          [
            "pigman",
            "workpost",
            "star",
            "chop",
            "haul",
            "spa",
            "ration",
            "star",
          ][i],
          "已收录 · " + set[i],
        ),
        pane(
          "隐藏组合 7 / 60",
          row(
            v.clue ? "夜班之王 · 夜猫子与永动机" : "#027  未知组合 1/2",
            update(() => (v.clue = !v.clue)),
            "一位不知疲倦的工人，似乎特别喜欢黑夜。",
            "star",
          ) +
            group(
              btn(
                "查看详情",
                ["C03", "G03", "C04", "G05", "E07", "D05", "A04", "F02"][i],
              ),
              btn("调整搭档", "B09"),
              btn("去排班", "I02"),
              btn("已知风险", "I06"),
            ),
        ),
      )
    );
  },
  F05: () =>
    pane(
      "季节与经营事件",
      pick(v, "event", ["寒冬备货", "稀有访客", "师徒", "竞赛", "委托"]) +
        (v.event && v.event !== "委托"
          ? row(
              ...{
                寒冬备货: ["查看建议", "D03", "先准备食物和燃料", "fire"],
                稀有访客: ["查看位置", "E04", "营地北侧来了新的访客", "paw"],
                师徒: ["查看关系", "E07", "让老伙伴带新人", "book"],
                竞赛: ["看结果", "F02", "本周的生产记录", "star"],
              }[v.event],
            )
          : row(
              "流浪商人 · 提交木头 20",
              () =>
                confirmDo("交换图鉴线索", "消耗 20 根木头，至少保留 30。", () =>
                  spending({ 木头: 20 }, () => {
                    S.traded = true;
                    done("获得新线索", "F04");
                  }),
                ),
              "仓内 " + S.stock.木头 + " · 保留 30",
              "cargo",
              false,
              S.traded ? "已提交" : S.stock.木头 < 50 ? "物资不足" : "",
            )) +
        group(
          btn("看位置", "E04"),
          btn("查看保留量", "D01"),
          btn("备货建议", "D03"),
          btn("选师徒", "E07"),
          btn("看结果", "F02"),
          btn("稍后再看", back),
          btn("忽略本次", home),
        ),
    ),
  F06: () =>
    pane(
      (v.topic || "物流 B") + " · 对照记录",
      pick(v, "week", ["上周", "本周", "换装前后 3 日"]) +
        statsPanel(
          v.week === "上周"
            ? [
                ["实际入库", "62"],
                ["平均等待", "2 分"],
                ["队伍耗粮", "30"],
              ]
            : v.week === "本周"
              ? [
                  ["实际入库", "74"],
                  ["平均等待", "1 分"],
                  ["队伍耗粮", "36"],
                ]
              : [
                  ["实际入库", "62 → 74"],
                  ["平均等待", "2 分 → 1 分"],
                  ["队伍耗粮", "30 → 36"],
                ],
        ) +
        note("本周换过工具，运输路线也有变化。") +
        group(
          btn("查影响来源", "F02"),
          btn("查看队员", "A02"),
          btn("查看堵点", "D08"),
          btn("恢复原安排", "B01"),
          btn("回周报", "F01"),
        ),
    ),
});
const policies = [
  ["养生摸鱼", "标准劳作", "极限 996"],
  ["基础口粮", "熟食待遇", "料理待遇"],
  ["短休", "常规", "充裕"],
];
function assignRoom(i) {
  S.rooms = S.rooms.map((n, k) => (k === i ? p.id : n === p.id ? -1 : n));
  done("住所已更新");
}
function chooseMany(i) {
  const a = (v.selected ??= []);
  v.selected = a.includes(i) ? a.filter((k) => k !== i) : [...a, i];
  render();
}
Object.assign(pages, {
  I01: () => {
    const cost = { 木板: 4, 金块: 4, 石头: 6 };
    return split(
      scene() + rally(),
      pane(
        "升级基地 · Lv." + S.level,
        costs(cost) +
          note(
            S.level < 5 ? "升级后新增 4 驻守位与 6 点后勤" : "已经升到顶级",
          ) +
          group(
            btn("查来源", "D01"),
            btn("看成员", "I03"),
            big(
              "升级基地",
              () =>
                confirmDo("确认升级", costs(cost), () =>
                  spending(cost, () => {
                    S.level++;
                    done("已升级", "I01");
                  }),
                ),
              "terminal",
              "",
              "",
              !S.owner ? "只有营地主人可以升级" : S.level >= 5 ? "已满级" : "",
            ),
          ),
      ),
    );
  },
  I02: () =>
    split(
      who() +
        group(
          btn("切换同伴", "A02"),
          btn("今晚跟随", () => changeMode("今晚跟随")),
          btn("回家待命", () => changeMode("回家待命")),
        ),
      pane(
        "排班 / " + p.shift,
        group(
          btn(
            "白班",
            update(() => (p.shift = "白班")),
          ),
          btn(
            "夜班",
            update(() => (p.shift = "夜班")),
            "",
            "",
            "",
            p.art === "bunnyman" ? "" : "需要夜行或永动机",
          ),
          btn("安排休养", () => changeMode("回家休息")),
        ) +
          S.rooms
            .map((a, i) =>
              row(
                ["北窝", "东窝", "西窝"][i] +
                  " · " +
                  (a === -1 ? "空闲" : html(S.pets[a].name)),
                () => assignRoom(i),
                a === p.id ? "已入住" : "选择此住所",
                "bed",
                a === p.id,
                a !== p.id && a !== -1 ? "已被占用" : "",
              ),
            )
            .join("") +
          group(
            btn("解除住所", () => assignRoom(-1)),
            btn(
              "改善住所",
              () =>
                confirmDo("改善住所", "木板 ×2、草 ×4", () =>
                  spending({ 木板: 2, 草: 4 }, () => {
                    p.improved = true;
                    done("改善完成", "I02");
                  }),
                ),
              "",
              "",
              "",
              p.improved ? "已改善" : "",
            ),
            btn("检查邻居", "I06"),
            btn("定位", "E04"),
          ),
      ),
    ),
  I03: () =>
    pane(
      "基地成员 · " + (S.owner ? "我是基地主人" : "成员视角"),
      btn("切换预览身份", set("owner", !S.owner)) +
        S.members
          .map((x, i) =>
            row(
              ["阿林", "小禾"][i],
              () =>
                confirmDo(
                  x ? "撤销授权" : "授权共管",
                  "仅影响此成员的基地操作权限。",
                  () => {
                    S.members[i] = !x;
                    done("授权已更新", "I03");
                  },
                ),
              x ? "撤销授权" : "授权共管",
              "paw",
              x,
              !S.owner ? "仅主人可操作" : "",
            ),
          )
          .join(""),
    ) +
    pane(
      "我的离队记录",
      row("小白 · 饿死", "E05", "查看复活与死亡地点", "heart") +
        row("小灰 · 已叛逃", "C01", "使用空球重新捕捉", "sphere"),
    ),
  I04: () =>
    pane(
      "营地制度 · 影响全部驻守伙伴",
      policies
        .map((options, i) =>
          pane(
            ["工作制度", "伙食待遇", "轮休时长"][i],
            tabs(options, S.policy[i], (value) => {
              if (!S.owner) return toast("仅基地主人可修改");
              confirmDo(
                "全营调整为 " + value,
                value === "极限 996"
                  ? "高耗粮与过劳风险。"
                  : "当前设定 " + S.policy[i],
                () => {
                  S.policy[i] = value;
                  done("制度已修改", "I04");
                },
              );
            }),
          ),
        )
        .join("") + btn("查看升级材料", "I01"),
    ),
  I05: () => {
    const selected = v.selected || [];
    return pane(
      "批量调整",
      grid(
        S.pets
          .map((a, i) =>
            btn(
              html(a.name),
              () => chooseMany(i),
              a.art,
              place(a),
              selected.includes(i) ? "active" : "",
            ),
          )
          .join(""),
        3,
      ) +
        pick(v, "batch", [
          "安排同一区域",
          "更改班次",
          "清空本设施",
          "全员恢复自动",
        ]) +
        group(
          btn("修改区域", "B06"),
          big("确认范围", () =>
            confirmDo(
              v.batch || "安排同一区域",
              "当前区域 " +
                zoneName(z) +
                "。已选择 " +
                selected.length +
                " 只。全员操作不限定名单。",
              () => {
                if (v.batch === "清空本设施") S.fixed = null;
                else
                  for (const a of S.pets) {
                    if (v.batch === "全员恢复自动") a.duty = "自动工作";
                    else if (selected.includes(a.id)) {
                      if (v.batch === "更改班次") a.shift = "白班";
                      else a.zone = S.area;
                    }
                  }
                done("排班已更新", "B08");
              },
            ),
          ),
        ),
    );
  },
  I06: () =>
    split(
      hero(
        "东窝与西窝",
        "building-bed",
        S.peace ? "相邻冲突已经解除" : "阿福与蛛牙相距 1.5 格，可能争窝。",
      ),
      pane(
        "选择调解方式",
        lines("候选 南窝 · 相距 4 格", "当前位置可能影响下一班效率") +
          group(
            btn("查看影响", "F04"),
            btn("预览空窝", "I02"),
            btn("安抚", set("peace", true, "已平息本次争执")),
            btn("先不处理", back),
            big("确认换窝", () =>
              confirmDo("交换住户", "把阿福安排到南窝。", () => {
                S.peace = true;
                done("不再相邻", "I06");
              }),
            ),
          ),
      ),
    ),
});
function craft() {
  const recipes = [
    ["草绳暗影球", "sphere", { 绳子: 2 }],
    ["伙伴球袋", "cargo", { 草: 6, 绳子: 2, 蜘蛛丝: 2 }],
    ["强化封印球", "ancient", { 金块: 4, 噩梦燃料: 2, 蜘蛛丝: 2, 绳子: 2 }],
    ["伙伴饲料", "ration", { 浆果: 3, 种子: 3 }],
    ["工匠齿轮", "gear", { 金块: 2, 燧石: 3, 树枝: 2 }],
  ];
  const [n, key, cost] = recipes[v.index || 0];
  return split(
    pane(
      "科技与配方",
      recipes
        .map(([t, k], i) =>
          row(
            t,
            update(() => (v.index = i)),
            i === 2 ? "炼金引擎" : "科学机器",
            k,
            v.index === i,
          ),
        )
        .join(""),
    ),
    pane(
      n,
      art(key, "illustration") +
        costs(cost) +
        group(
          btn("查看来源", "D01"),
          btn(
            "模拟采集",
            update(() => {
              for (const k in cost) S.stock[k] = (S.stock[k] || 0) + cost[k];
            }),
          ),
          big("制作", () =>
            spending(cost, () => {
              S.inventory.push(n);
              if (key === "ration") S.food[1] += 4;
              done(
                "已制作" + n,
                ["sphere", "ancient"].includes(key)
                  ? "C01"
                  : key === "gear"
                    ? "C05"
                    : key === "ration"
                      ? "A04"
                      : "C02",
              );
            }),
          ),
        ),
    ) + btn("建造设施", "D05"),
  );
}
Object.assign(pages, {
  J01: () =>
    pane(
      v.title || "更换收货箱",
      v.detail || "将更改北部林场两位伙伴的送货去向。",
    ) +
    group(
      btn("取消，返回修改", back),
      big(v.label || "确认更换", () => {
        const cb = v.fn;
        if (!cb) return changeDest(1);
        back();
        cb();
      }),
    ),
  J02: () =>
    pane(
      v.reason || "当前选择无法提交",
      grid(
        [
          ["暂无伙伴", "先打开球袋", "C02"],
          ["无设施", "查看配方", "J04"],
          ["材料不足", "查来源", "D01"],
          ["无权限", "查看库存", "D01"],
          ["木牌已解绑", "重新选择区域", "B02"],
          ["网络中断", "重新核实状态", back],
        ]
          .map(([a, b, c]) => row(a, c, b, "alert"))
          .join(""),
      ),
    ),
  J03: () =>
    split(
      who(),
      pane(
        "伙伴状态",
        grid(
          [
            "跟我走",
            "原地待命",
            "回家待命",
            "去休养",
            "恢复原安排",
            "加入基地",
            "今晚跟随",
          ]
            .map((a, i) =>
              btn(a, () => {
                p.follow = i === 0 || i === 6;
                changeMode(i === 4 ? "正在" + p.duty : a);
              }),
            )
            .join(""),
        ) +
          group(
            btn("安排住所", "I02"),
            btn("查看位置", "E04"),
            btn("升级", "I01"),
          ),
      ),
    ),
  J04: craft,
  J05: () =>
    pane(
      "世界设置 · 房主",
      [
        [true, false],
        [15, 20, 30],
        [6, 9, 12, 16, 25],
        [12, 18, 25],
      ]
        .map((options, i) =>
          pane(
            ["首次提示", "满血基础捕获率 %", "每人同层伙伴总数", "营地半径"][i],
            tabs(
              i ? options : ["开启", "关闭"],
              options.indexOf((v.c || S.config)[i]),
              (_, k) => {
                v.c ??= [...S.config];
                v.c[i] = options[k];
                render();
              },
            ),
          ),
        )
        .join("") +
        group(
          btn("取消", back),
          btn(
            "恢复默认",
            update(() => (v.c = [true, 20, 25, 25])),
          ),
          big("应用设置", () => {
            S.config = v.c || S.config;
            done("已应用，仅本次演示");
          }),
        ),
    ),
  J06: () =>
    split(
      mapView(false),
      pane(
        zoneName(z),
        lines(
          z.bound ? "已绑定" : "木牌已失效",
          z.pos,
          "半径 " + z.radius + " 格",
        ) +
          group(
            btn("改名", () => go("D02", { type: "zone" })),
            btn("去监工台", "B06"),
            btn("显示范围", "B11"),
            btn(
              "模拟损毁",
              update(() => (z.bound = false), "原任务需要重新选区"),
            ),
            btn("重新派工", "B02"),
            btn("检查仓库", "D08"),
          ),
      ),
    ),
});
