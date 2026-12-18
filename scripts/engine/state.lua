-- Состояние партии. Хранится в глобальной переменной S и сохраняется
-- вместе с игрой (onSave), поэтому переживает перезагрузку стола.
State = {}

function State.new()
  return {
    version = 1,
    layout_version = "",
    started = false,
    ended = false,
    round = 0,          -- номер круга (0 — подготовка)
    turn = 0,           -- номер хода внутри круга
    current = nil,      -- чей сейчас ход (цвет)
    first = nil,        -- кто ходил первым: с него начинается новый круг
    zero_price = Data.rules.zero_price ~= false, -- «Цена нуля» (ТЗ 2.1): правило игры с 10.12.2026
    pending = {},       -- [цвет] = guid карты, которую игрок сейчас разыгрывает
    permanents = {},    -- [guid постоянной карты] = {author = цвет, id} — для лимита
    winner = nil,       -- цвет Победителя (этап 5)
    changer_off = false, -- Меняла убран законом Победителя (ТЗ 2.5.2)
    perm_seq = 0,       -- счётчик розыгрышей постоянных карт (новые срабатывают первыми)
    order = {},         -- цвета игроков партии по кругу
    players = {},       -- [цвет] = {class = id, res = {id = число}, name = "..."}
    board_guids = {},   -- [цвет] = guid таблички с именем на столе
    token_bases = {},   -- [guid подставки] = {color, rid}
    token_stacks = {},  -- ["цвет_ресурс"] = guid столбика жетонов
    token_zones = {},   -- ["цвет_ресурс"] = guid скрытой зоны над Влиянием/Богатством
    patrons = {},       -- [сословие] = {holder = цвет или "center", guid}
    log_public = {},
    log_full = {},
    log_header = {},
  }
end

function State.player(color)
  S.players[color] = S.players[color] or {}
  return S.players[color]
end
