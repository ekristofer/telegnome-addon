test("addon loads and logs in", function()
    check(TG and TG.db, "TG.db exists")
    check(TG.db.settings and TG.db.settings.notify ~= nil, "settings filled in")
end)
