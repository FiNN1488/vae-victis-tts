-- Состояние партии. Хранится в глобальной переменной S и сохраняется
-- вместе с игрой (onSave), поэтому переживает перезагрузку стола.
State = {}

function State.new()
  return {
    version = 1,
    layout_version = "",
    started = false,
    ended = false,
    round = 0,          -- номер круга (ход появится на этапе 3)
    turn = 0,           -- номер хода внутри круга
    winner = nil,       -- цвет Победителя (этап 5)
    order = {},         -- цвета игроков партии по кругу
    players = {},       -- [цвет] = {class = id, res = {id = число}, name = "..."}
    board_guids = {},   -- [цвет] = guid планшета ресурсов на столе
    log_public = {},
    log_full = {},
    log_header = {},
  }
end

function State.player(color)
  S.players[color] = S.players[color] or {}
  return S.players[color]
end
