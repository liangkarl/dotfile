-- Plugin: auto-pairs
-- https://github.com/jiangmiao/auto-pairs
-- https://github.com/Krasjet/auto.pairs

-- Avoid conflict with edit motion"
return { -- enhance [/{/'..., auto balance pairs
  'Krasjet/auto.pairs',
  init = function()
    -- Reserve Alt+b/B for the Bash word motions, including buffer-local maps.
    vim.g.AutoPairsShortcutBackInsert = ''
    -- Reserve virtual-text cycling and dismissal keys, including buffer-local maps.
    vim.g.AutoPairsMoveCharacter = (vim.g.AutoPairsMoveCharacter or "()[]{}\"'")
      :gsub('%[', ''):gsub('%]', '')
    vim.g.AutoPairsShortcutFastWrap = ''
  end
}
