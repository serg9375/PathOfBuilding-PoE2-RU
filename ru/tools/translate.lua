-- Переводит строки из файла русским слоем (headless) и печатает "исходная<TAB>перевод".
-- Запуск из src: luajit ..\ru\tools\translate.lua <файл с английскими строками, по одной на строку>
local inputPath = arg[1]
RU_COVERAGE = true
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
dofile("HeadlessWrapper.lua")
local f = assert(io.open(inputPath, "rb"))
for line in f:lines() do
	line = line:gsub("\r$", "")
	print(line .. "\t" .. russian.Translate(line))
end
