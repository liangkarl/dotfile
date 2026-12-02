-- Plugin: auto-pairs
-- https://github.com/jiangmiao/auto-pairs
-- https://github.com/Krasjet/auto.pairs

-- Avoid conflict with edit motion"
return { -- enhance [/{/'..., auto balance pairs
  'Krasjet/auto.pairs',
  init = function()
    -- Reserve Alt+b/B for the Bash word motions, including buffer-local maps.
    vim.g.AutoPairsShortcutBackInsert = ''
  end
}
