function simulateDeath() {
  const a = S.pets[2];
  if (a.dead || a.inBall) return toast("这只伙伴当前不在场上。");
  a.dead = true;
  a.hp = 0;
  a.status = "倒下";
  a.follow = false;
  S.revive = 0;
  log("死因 · 饿死", "E05", a.id);
  render();
}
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
      btn("免打扰 · " + S.dnd, () => go("E06", { mode: "免打扰" }), "gear"),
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
      debugBtn("模拟遇袭", petGo(5, "E08")),
      debugBtn("模拟死亡", simulateDeath),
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
  const a = S.pets.find((pet) => pet.dead);
  if (!a)
    return pane(
      "伙伴复活",
      note("没有等待复活的伙伴。历史记录仅供查找掉落物。", "heart") +
        row(
          "历史 · " + html(S.pets[2].name),
          petGo(2, "E04", { event: "历史死亡地点" }),
          "追踪上次死亡地点，不追踪当前伙伴",
          "search",
        ) +
        group(
          btn("查看离队记录", "I03"),
          btn("返回伙伴名单", "A02"),
          debugBtn("模拟死亡", simulateDeath),
        ),
    );
  const cost = { 木头: 12, 石头: 9, 绳子: 2, 噩梦燃料: 1, 草: 4 };
  return split(
    hero(
      html(a.name) + " · " + a.species,
      a.art,
      "第 35 天 · 饿死 · 货物与装备落在原地",
    ) + btn("追踪死亡地点", petGo(a.id, "E04", { event: "死亡地点" })),
    pane(
      "复活档案",
      S.revive === 2
        ? big("查看球袋", petGo(a.id, "C02"))
        : S.revive === 1
          ? note("已付款，剩余 0.4 天。离开后进度保留。") +
            group(debugBtn("快进到可领取", set("revive", 3)), btn("离开", home))
          : S.revive === 3
            ? big("领回专属球", () => {
                a.dead = false;
                a.hp = a.max / 2;
                a.inBall = true;
                a.status = "球内";
                a.zone = -1;
                a.cargo = 0;
                S.revive = 2;
                S.me = a.id;
                done("领回成功", "C02");
              })
            : costs(cost) +
              group(
                big("开始复活", () =>
                  confirmDo("确认支付", costs(cost), () =>
                    spending(cost, () => {
                      S.revive = 1;
                      S.me = a.id;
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
    const a = isGuard(p) ? p : S.pets[5];
    return split(
      who(a) + btn("查看战备", "E02", "guard"),
      pane(
        html(a.name) + " · 战斗指令",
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
                S.me = a.id;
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
  E06: () => {
    const mode = v.mode || "互动";
    return split(
      who() + pick(v, "mode", ["互动", "免打扰", "邀请频率"]),
      mode === "互动"
        ? pane(
            "陪伴" + html(p.name),
            grid(
              ["摸摸", "夸奖", "安抚", "检查伤势", "一起休息", "呼唤"]
                .map((a) => btn(a, () => interact(a)))
                .join(""),
            ) + group(btn("主动邀约", "E09"), btn("关系与回忆", "E07")),
          )
        : mode === "免打扰"
          ? pane(
              "全局设置",
              pick(S, "dnd", ["正常", "仅紧急", "全部静默"]) +
                pick(S, "period", ["到天亮", "一个游戏日", "手动关闭"]) +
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
                      S.period = "手动关闭";
                      S.habit = "自然";
                    }),
                  ),
                ),
            )
          : pane(
              "全部伙伴共用邀请次数",
              pick(S, "habit", ["安静", "自然", "活跃"]) +
                note(
                  {
                    安静: "停止主动邀约",
                    自然: "每个游戏日最多一次",
                    活跃: "每天最多两次，至少间隔半天",
                  }[S.habit],
                ),
            ),
    );
  },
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
    const pet = isGuard(p) ? p : S.pets[5];
    return split(
      who(pet) +
        group(
          debugBtn("模拟受击", () => {
            pet.hp = Math.max(5, pet.hp - 36);
            pet.status = pet.hp < 53 ? "正在撤退" : "交战中";
            log("遭到猎犬攻击，生命 " + pet.hp, "E04", pet.id);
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
        html(pet.name) + " · 交战反馈",
        note(
          "生命不足 35% 主动撤退。回到安全位置且生命达到 65% 才可重新接战。",
        ) +
          group(
            btn("战吼 6秒", petGo(pet.id, "G09", { skill: "战吼" })),
            btn("减速 3秒", petGo(pet.id, "G09", { skill: "减速" })),
            btn("查看补给", "D01"),
            btn(
              "立即撤回",
              update(() => (pet.status = "撤回途中")),
            ),
            btn(
              "回家休养",
              update(() => (pet.status = "回家休息")),
            ),
            btn("查看战况", petGo(pet.id, "F02", { mode: "战斗" })),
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
function returnToReport() {
  const i = stack.findLastIndex(
    (page) => page.id === "F06" || page.id === "F01",
  );
  if (i < 0) return go("F01");
  stack.length = i + 1;
  v.onBack = null;
  back();
}

function openForest() {
  go("D08", { fromReport: true });
}

function forestStatus() {
  const area = S.zones[0],
    dest = S.boxes[area.dest];
  if (!area.bound) return "北林木牌已解绑";
  if (dest && !acceptsWood(dest)) return "北林收货箱已满或拒收";
  if (area.delivered) return "北林已恢复交货 · 实收 " + area.delivered + " 根";
  return "已调整路线 · 等待下一批交货";
}

function reportMetrics() {
  return [
    {
      label: "生产 S",
      icon: "chop",
      values: [
        ["木材产量", "362 根", "426 根"],
        ["矿石产量", "201 件", "218 件"],
        ["料理产量", "73 份", "86 份"],
      ],
      cause: "木材产量上升，运输未跟上。调整派工前先确认仓库有空位。",
      links: [
        ["查看生产计划", "D03"],
        ["调整工种", () => go("A02", { jobPick: true })],
      ],
    },
    {
      label: "物流 B",
      icon: "haul",
      values: [
        ["运输等待", "100 分", "132 分"],
        ["木材入库", "338 根", "366 根"],
        ["满仓天数", "1 天", "2 天"],
      ],
      cause: "北林连续两天满仓，等待时间增加 32%。清出空间或改送木材专用箱。",
      links: [
        ["检查收货箱", openForest],
        ["新建木箱", () => go("D05", { building: 4 })],
        [
          "调整运输",
          () => {
            S.area = 0;
            go("B10");
          },
        ],
      ],
    },
    {
      label: "满意度 A",
      icon: "heart",
      values: [
        ["平均满意度", "77", "83"],
        ["缺餐次数", "8 次", "3 次"],
        ["相邻冲突", "0 次", "1 次"],
      ],
      cause: "东窝和西窝过近，两位住户休息时互相干扰。",
      links: [
        ["调整住处", "I06"],
        ["查看生活保障", "I04"],
      ],
    },
    {
      label: "防御 B",
      icon: "guard",
      values: [
        ["击退袭击", "3 次", "4 次"],
        ["战备消耗", "15 份", "19 份"],
        ["受伤次数", "6 次", "9 次"],
      ],
      cause: "两次接战时缺少战备，检查补给仓取用权限。",
      links: [
        ["调整战备", "E02"],
        ["查看守卫", petGo(5, "F02", { mode: "战斗" })],
      ],
    },
    {
      label: "储备 S",
      icon: "storage",
      values: [
        ["木材净增", "40 根", "56 根"],
        ["食物净增", "6 份", "14 份"],
        ["战备结余", "2 份", "5 份"],
      ],
      cause: "仓储余量充足，检查各仓库保留量，避免误用过冬食物。",
      links: [
        ["检查仓库", "D01"],
        ["查看账本", "F03"],
      ],
    },
    {
      label: "育种 C",
      icon: "egg",
      values: [
        ["成功孵化", "1 只", "1 只"],
        ["新增词条", "2 个", "1 个"],
        ["新物种", "1 种", "0 种"],
      ],
      cause: "本周的后代没有新增物种。先比较亲代词条，再挑选下一对。",
      links: [
        ["对比亲代", "H06"],
        ["打开孵化巢", "H04"],
      ],
    },
  ];
}

function forestPath() {
  const area = S.zones[0],
    field = S.boxes[area.store],
    carrier = S.pets.find(
      (a) => a.zone === 0 && a.duty === "搬运" && !a.dead && !a.inBall,
    );
  const steps = [["workpost", zoneName(area)]];
  if (field)
    steps.push(
      ["storage", boxTitle(field)],
      ["haul", carrier ? html(carrier.name) : "未派搬运"],
    );
  else steps.push(["pigman", "采集者自送"]);
  steps.push(["terminal", destination(area)]);
  return (
    '<div class="forestPath">' +
    steps
      .map(([icon, label]) => "<span>" + art(icon) + label + "</span>")
      .join("<i>→</i>") +
    "</div>" +
    note(forestStatus(), "cargo")
  );
}

function weeklyDetail() {
  const metrics = reportMetrics();
  const summary = metrics.find((m) => m.label === v.topic) || metrics[1];
  const topic = metrics.indexOf(summary);
  const week = v.week || "前后对比";
  const content = summary.values
    .map(([name, last, now]) =>
      pair(
        name,
        week === "上周" ? last : week === "本周" ? now : last + " → " + now,
      ),
    )
    .join("");
  return split(
    pane(
      summary.label,
      pick(v, "week", ["上周", "本周", "前后对比"]) +
        content +
        note("第 35 天结算 · 保留当时的记录", "book"),
    ),
    pane(
      week === "上周" ? "与本周的变化" : "主要原因",
      note(summary.cause, summary.icon) +
        (topic === 1
          ? forestPath()
          : topic === 0
            ? note(
                "本期肉丸 " +
                  (S.cooking?.made || 0) +
                  " 份，用肉 " +
                  (S.cooking?.used || 0) +
                  " 份",
                "ration",
              )
            : "") +
        group(
          ...summary.links.map(([t, fn], i) => (i ? btn(t, fn) : big(t, fn))),
        ),
    ) +
      group(
        btn("查看其它分项", () => go("F01")),
        btn("回周报", returnToReport),
      ),
  );
}
function contribution(a) {
  const past = [
    ["木材", "根", 62, 74, 12],
    ["运输", "件", 86, 132, 0],
    ["收获", "份", 24, 31, 4],
    ["烹饪", "锅", 7, 11, 2],
    ["采蜜", "份", 22, 29, 2],
    ["巡逻", "次", 6, 9, 0],
    ["播种", "格", 26, 28, 4],
    ["采集", "份", 12, 17, 3],
  ][a.id];
  if (!past) return note("新成员，等待三个有效工作日后对比。");
  const [name, unit, before, after, bonus] = past;
  const rows =
    v.mode === "战斗"
      ? a.id === 5
        ? [
            ["有效伤害", "3860"],
            ["承伤", "620"],
            ["保护主人", "3 次"],
            ["技能触发", "8 次"],
            ["战备消耗", "1.2 份"],
          ]
        : null
      : v.mode === "换装前后"
        ? [
            [name, before + unit + " → " + after + unit],
            ["变化", "+" + (after - before) + unit],
            ["对比时间", "前后各 3 个有效日"],
          ]
        : [
            [name, after + unit],
            ["含额外收益", bonus + unit],
            ["作业时间", 240 + a.id * 8 + " 秒"],
            ["赶路", 120 + a.id * 4 + " 秒"],
          ];
  if (!rows) return note("本期没有参战记录。");
  return (
    statsPanel(rows) +
    (v.mode === "换装前后"
      ? note("同期路线与装备均有变化，无法单独归因。")
      : "")
  );
}

function openKitchen() {
  S.job = S.products.findIndex((item) => item.name === "肉丸");
  go("D04");
}

function openRelay() {
  S.area = 0;
  go("B10");
}

function currentResults() {
  const wood = S.zones[0].delivered || 0,
    made = S.cooking?.made || 0,
    used = S.cooking?.used || 0;
  return (
    '<div class="todayStats">' +
    row("木头送达 " + wood + " 根", openForest, forestStatus(), "haul") +
    row(
      "肉丸出锅 " + made + " 份",
      openKitchen,
      made
        ? html(S.cooking.chef) + " · 用肉 " + used + " 份"
        : "先选肉丸库存目标",
      "ration",
    ) +
    row(
      S.firstRelay ? "黄金伐木队" : "搭档线索",
      () => go("F04", { kind: "搭档" }),
      S.firstRelay ? "已收录 · 查看首次交接" : "试着让两只伙伴合作送木头",
      S.firstRelay ? "star" : "book",
    ) +
    "</div>"
  );
}

function teamMemory() {
  const memory = S.firstRelay;
  if (!memory)
    return pane(
      "未发现 · 搭档线索",
      note(
        "让一只伙伴在林场把木头存进附近的箱子，再由另一只伙伴从箱子取货，送到基地。自己送回不算交接。",
      ) +
        forestPath() +
        group(big("设置木箱交接", openRelay), btn("查看运输路线", openForest)),
    );
  memory.seen = true;
  return pane(
    "黄金伐木队 · 首次交接",
    '<div class="honorMark">' +
      art("star") +
      "<div>第 " +
      memory.day +
      " 天 · " +
      html(memory.area) +
      "<br>" +
      html(memory.collector) +
      " 把木头交给 " +
      html(memory.carrier) +
      "，第一次合作送回 " +
      memory.amount +
      " 根。</div></div>" +
      group(
        ...[memory.collector, memory.carrier].map((name) => {
          const partner = S.pets.find((a) => a.name === name);
          return partner
            ? btn(html(name) + "的回忆", petGo(partner.id, "E07"))
            : "";
        }),
        btn("调整运输", openRelay),
      ),
  );
}

const medals = ["生产冠军", "运输冠军", "战斗冠军", "最佳新人"];
function awards() {
  return grid(
    [0, 1, 5, 7]
      .map((id, i) =>
        row(
          html(S.pets[id].name),
          petGo(id, "F02", {
            mode: id === 5 ? "战斗" : "工作",
            award: medals[i],
          }),
          medals[i],
          S.pets[id].art,
        ),
      )
      .join(""),
  );
}

function currentMilestones() {
  const made = S.cooking?.made || 0,
    wood = S.zones[0].delivered || 0;
  return pane(
    "本期里程碑",
    row(
      made ? "炉火初旺" : "第一锅肉丸",
      openKitchen,
      made
        ? html(S.cooking.chef) + " · 累计 " + made + " 份"
        : "完成一次烹饪后点亮",
      made ? "star" : "smelt",
    ) +
      row(
        wood ? "运木初成" : "第一批木头",
        openForest,
        wood ? "北林送达 " + wood + " 根" : "让第一批木头进仓",
        wood ? "star" : "chop",
      ) +
      row(
        S.firstRelay ? "黄金伐木队" : "搭档线索",
        () => {
          v.kind = "搭档";
          render();
        },
        S.firstRelay ? "首次交接已收录" : "试试两只伙伴接力",
        S.firstRelay ? "star" : "haul",
      ),
  );
}

Object.assign(pages, {
  F01: () =>
    pane("本期实绩 · 进行中", currentResults()) +
    pane(
      "灰松营地 · 第 35 天封账　评级 A / 历史最高 S",
      grid(
        reportMetrics()
          .map(({ label, icon, values }) =>
            btn(
              label,
              () => go("F06", { topic: label }),
              icon,
              values[0][0] + " " + values[0][2],
            ),
          )
          .join(""),
        3,
      ),
    ) +
    group(
      btn("新纪录与组合", "F04", "book"),
      btn("上期荣誉", () => go("F04", { kind: "称号" }), "star"),
      btn("与上周对比", "F06"),
      btn("七天账本", "F03"),
      btn("经营事件", "F05"),
    ),
  F02: () => {
    const memory = S.firstRelay;
    const participant =
      memory && [memory.carrier, memory.collector].includes(p.name);
    const chef = S.cooking?.chef === p.name && S.cooking.made;
    return split(
      who() +
        group(
          btn("工具收益", "C05"),
          btn("词条状态", "C04"),
          btn("看合作", "F04"),
        ),
      (participant
        ? row(
            "首次交接 · 黄金伐木队",
            () => go("F04", { kind: "搭档" }),
            html(memory.area) + " · " + memory.amount + " 根",
            "star",
          )
        : "") +
        (chef
          ? row(
              "本期厨房成绩",
              openKitchen,
              "累计烹饪 " +
                S.cooking.made +
                " 份 · 消耗肉 " +
                S.cooking.used +
                " 份",
              "ration",
            )
          : "") +
        pane(
          "第 35 天封账 · " + (v.award || html(p.name) + "的贡献"),
          pick(v, "mode", ["工作", "战斗", "换装前后"]) + contribution(p),
        ) +
        (p.id === 5
          ? group(btn("战况", "E08"), btn("战备", "E02"))
          : group(btn("安排运输", openRelay), btn("查堵点", openForest))) +
        btn("回周报", returnToReport),
    );
  },
  F03: () => {
    const archive = v.archive;
    const totals = [
      [426, 310],
      [218, 150],
      [86, 72],
      [24, 19],
    ];
    const day = v.day || 35;
    const share = (n) => Math.floor(n / 7) + (day - 29 < n % 7 ? 1 : 0);
    function entry(name, inc, out, icon, target) {
      const value =
        v.kind === "支出" ? out : v.kind === "净变化" ? inc - out : inc;
      return row(
        name + "　" + value,
        target,
        "收入 " + inc + "　支出 " + out,
        icon,
      );
    }
    return pane(
      "七天账本",
      tabs(["本期进行中", "第 35 天封账"], archive ? 1 : 0, (_, i) => {
        v.archive = i === 1;
        render();
      }) +
        (archive
          ? group(
              btn(
                "前一天",
                update(() => {
                  v.day = Math.max(29, day - 1);
                  v.total = false;
                }),
              ),
              v.total ? "第 29 至 35 天" : "第 " + day + " 天",
              btn(
                "后一天",
                update(() => {
                  v.day = Math.min(35, day + 1);
                  v.total = false;
                }),
              ),
              btn(
                "七天合计",
                update(() => (v.total = true)),
              ),
            )
          : note(
              "本期只统计实际送达、出锅与烹饪用肉。中转箱存货不计入基地。",
            )) +
        pick(v, "kind", ["收入", "支出", "净变化"]) +
        (archive
          ? ["木头", "石头", "食物", "战备"]
              .map((name, i) => {
                const [inc, out] = totals[i].map((n) =>
                  v.total ? n : share(n),
                );
                return entry(
                  name,
                  inc,
                  out,
                  ["chop", "mine", "ration", "guard"][i],
                  i === 3 ? "E02" : "D01",
                );
              })
              .join("")
          : entry("木头", S.zones[0].delivered || 0, 0, "chop", openForest) +
            entry("肉丸", S.cooking?.made || 0, 0, "ration", openKitchen) +
            entry("肉", 0, S.cooking?.used || 0, "supply", openKitchen)) +
        group(
          btn("查看运输路线", openForest),
          btn(
            "查看厨师",
            petGo(
              S.pets.find((a) => a.name === S.cooking?.chef)?.id ?? 3,
              "F02",
            ),
          ),
          btn("回周报", returnToReport),
        ),
    );
  },
  F04: () => {
    const options = [
      "搭档",
      "料理",
      "称号",
      "物种",
      "形态",
      "词条",
      "觉醒",
      "布局",
    ];
    const tab = v.kind || "搭档";
    const index = options.indexOf(tab);
    const recipes = S.cooking?.made;
    const extras = [
      [html(p.species), p.art, "C03"],
      [["幼年", "成年", "特殊进化"][p.stage], p.art, "G01"],
      ["先天词条", "star", "C04"],
      [html(p.skill), "chop", "G05"],
      ["恒温休养区", "spa", "D05"],
    ][index - 3];
    const body =
      tab === "称号"
        ? split(pane("第 35 天 · 上期荣誉", awards()), currentMilestones())
        : tab === "搭档"
          ? split(
              teamMemory(),
              pane(
                "隐藏组合 " + (S.firstRelay ? 8 : 7) + " / 60",
                note(
                  S.traded
                    ? "商人线索：夜班伙伴需要夜猫子和永动机两项天赋。"
                    : "#027  未知组合 · 一位不知疲倦的工人，似乎特别喜欢黑夜。",
                  "book",
                ) +
                  group(
                    btn("去排班", "I02"),
                    btn("调整搭档", "B09"),
                    btn("已知风险", "I06"),
                  ),
              ),
            )
          : tab === "料理"
            ? split(
                hero(
                  recipes ? "已收录 · 肉丸" : "未收录 · 料理",
                  "ration",
                  recipes
                    ? html(S.cooking.chef) + " 已做 " + recipes + " 份肉丸"
                    : "让厨师完成第一锅肉丸",
                ),
                currentMilestones(),
              )
            : pane(
                tab + " · " + html(p.name),
                row(extras[0], extras[2], "查看详情", extras[1]),
              );
    return (
      tabs(
        ["搭档", "料理", "称号", "更多分类"],
        index > 2 ? 3 : index,
        (name, i) => {
          if (i === 3) {
            v.more = !v.more;
          } else {
            v.kind = name;
            v.more = false;
          }
          render();
        },
      ) +
      (v.more ? pick(v, "kind", options.slice(3)) : "") +
      body +
      btn("回周报", returnToReport)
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
  F06: weeklyDetail,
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
                (i < 3
                  ? ["北窝", "东窝", "西窝"][i]
                  : S.bedSites[i - 3][0] + "新窝 #" + (i - 2)) +
                  " · " +
                  (a === -1 ? "空闲" : html(S.pets[a].name)),
                () => assignRoom(i),
                (a === p.id ? "已入住" : "选择此住所") +
                  (i < 3 ? "" : " · " + S.bedSites[i - 3][1]),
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
      debugBtn("切换预览身份", set("owner", !S.owner)) +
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
      row(
        html(S.pets[2].name) + " · " + (S.pets[2].dead ? "饿死" : "历史记录"),
        "E05",
        "查看死亡地点",
        "heart",
      ) + row("山猫 · 叛逃记录", "C01", "使用空球重新捕捉", "sphere"),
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
          debugBtn(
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
            debugBtn(
              "模拟损毁",
              update(() => (z.bound = false), "原任务需要重新选区"),
            ),
            btn("重新派工", "B02"),
            btn("检查仓库", "D08"),
          ),
      ),
    ),
});
