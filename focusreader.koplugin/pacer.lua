-- Timed advance extension for tvventykeys' Focus Reader v1.2.0 (MIT).
-- Local pacing estimates, not eye tracking or a comprehension measurement.
local UI = require("ui/uimanager")
local _ = require("gettext")
local Pacer = {}
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function number(v, fallback)
    v = tonumber(v)
    return v and v == v and v ~= math.huge and v ~= -math.huge and v or fallback
end
local function now()
    local time = require("ui/time")
    return time.to_s(time.now())
end
function Pacer.wordUnits(text)
    if type(text) ~= "string" then return 0 end
    local count = 0
    for token in text:gmatch("%S+") do
        if token:find("[%w\128-\255]") then count = count + 1 end
    end
    -- Dense CJK text has few spaces. Use approximate word equivalents
    -- rather than interpreting an entire unspaced line as one word.
    local dense = 0
    for first, second in text:gmatch("([\227-\233])([\128-\191])[\128-\191]") do
        if first:byte() > 227 or second:byte() >= 129 then dense = dense + 1 end
    end
    return math.max(count, dense / 2)
end
function Pacer.seconds(words, wpm, word_mode, sentences)
    return clamp(math.max(1, words) * 60 / clamp(wpm,80,450)
        + math.min(sentences or 0, 4) * 0.15, word_mode and 0.4 or 0.9, 30)
end
function Pacer.learn(previous, words, elapsed, max_elapsed)
    if words < 2 or elapsed < 0.7 or elapsed > (max_elapsed or 45) then return previous, false end
    local observed = words * 60 / elapsed
    if observed < 60 or observed > 600 then return previous, false end
    observed = clamp(observed,80,450)
    -- One sample can change the learned pace by at most 10%.
    return clamp(previous * 0.8 + clamp(observed,previous*0.5,previous*1.5) * 0.2,80,450), true
end
function Pacer.install(Class)
    local init, start, stop, move = Class.init, Class.start, Class.stop, Class.moveFocus
    function Class:pacerWPM()
        return self.pacer_adaptive and self.pacer_learned_wpm or self.pacer_wpm
    end
    function Class:pacerVisible()
        if not self.ui or not self.ui.document or not self.supported then return false end
        local highlight = self.ui.highlight
        if highlight and (highlight.hold_pos or highlight.selected_text) then return false end
        if type(UI.getTopmostVisibleWidget) ~= "function" then return false end
        local top = UI:getTopmostVisibleWidget()
        return top == self.ui or (self.view and top == self.view.dialog)
    end
    function Class:pacerCancel()
        if self._pacer_callback and UI.unschedule then UI:unschedule(self._pacer_callback) end
        self._pacer_due = nil
    end
    function Class:pauseTimedAdvance()
        self.pacer_running = false
        self:pacerCancel()
        self._pacer_sample, self._pacer_page_sample = nil, nil
    end
    function Class:pacerText(line)
        local doc = self.ui.document
        local x, y, w, h = line.x,line.y,line.w,line.h
        local a,b = {x=x+1,y=y+h/2},{x=x+w-1,y=y+h/2}
        if self.ui.paging then
            local transform = self.view.screenToPageTransform
            if type(transform) ~= "function" then return nil end
            local ok,pa = pcall(transform,self.view,a)
            local good,pb = pcall(transform,self.view,b)
            if not ok or not good or not pa or not pb or pa.page ~= pb.page then return nil end
            a,b = pa,pb
        end
        local ok,result = pcall(doc.getTextFromPositions,doc,a,b,true)
        return ok and type(result) == "table" and result.text or nil
    end
    function Class:pacerSpan(first, last)
        local word_mode = self.word_mode and self.style == "color" and not self.ui.paging
        local sequence = word_mode and self.words or self.lines
        self._pacer_text = self._pacer_text or {}
        local words, sentences = 0,0
        for i = first, math.min(last,#(sequence or {})) do
            local entry = sequence[i]
            if entry then
                local info = self._pacer_text[entry]
                if not info then
                    local text = word_mode and entry.word_text or self:pacerText(entry)
                    local n = Pacer.wordUnits(text)
                    -- Missing PDF/EPUB text: a bounded geometric estimate.
                    if n == 0 then n = word_mode and 1 or clamp((entry.w or 120) / math.max(1,(entry.h or 20)*3),2,25) end
                    local _, punctuation = (text or ""):gsub("[%.%!%?;:]","")
                    info = {words=n,sentences=punctuation};self._pacer_text[entry]=info
                end
                words,sentences = words+info.words,sentences+info.sentences
            end
        end
        return words,sentences,word_mode
    end
    function Class:pacerBudget(initial)
        local count = self:getFocusLineCount()
        local first = self.index
        if not initial and self.step_mode ~= "block" then first = self.index+count-1 end
        return self:pacerSpan(first,self.index+count-1)
    end
    function Class:pacerObservePage()
        if not self.pacer_adaptive or self.enabled or self._pacer_automatic or not self:pacerVisible()
            or (self.view and self.view.view_mode == "scroll") then
            self._pacer_page_sample = nil;return
        end
        local location = self:getLocation()
        local previous = self._pacer_page_sample
        if previous and previous.location == location then return end
        if previous and type(location)=="number" and location==previous.location+1 then
            local elapsed = now()-previous.at
            if previous.words >= 20 and elapsed >= 8 then
                local learned,valid = Pacer.learn(self.pacer_learned_wpm,previous.words,elapsed,300)
                if valid then self.pacer_learned_wpm=learned;self.settings:saveSetting("pacer_learned_wpm",learned) end
            end
        end
        local getter = self.view and self.view.getCurrentPageLineWordCounts
        local words
        if type(getter)=="function" then
            local ok,_,count = pcall(getter,self.view)
            if ok and type(count)=="number" then words=count end
        end
        self._pacer_page_sample = words and words>=20 and {location=location,at=now(),words=words} or nil
    end
    function Class:pacerBeginSample(initial)
        if not self.enabled or not self:pacerVisible() then self._pacer_sample=nil;return end
        local words = self:pacerBudget(initial)
        self._pacer_sample = {at=now(),words=words,location=self:getLocation(),index=self.index}
    end
    function Class:pacerArm(initial, page_turned)
        self:pacerCancel()
        if not self.pacer_running or not self.enabled then return end
        local words,sentences,word_mode = self:pacerBudget(initial)
        if words <= 0 then self:pauseTimedAdvance();return end
        local delay = Pacer.seconds(words,self:pacerWPM(),word_mode,sentences) + (page_turned and 0.7 or 0)
        self._pacer_due = now()+delay
        UI:scheduleIn(delay,self._pacer_callback)
    end
    function Class:pacerTick()
        if not self.pacer_running or not self.enabled then return end
        -- Never catch up a backlog after sleep, a modal, or a stalled renderer.
        if not self:pacerVisible() or not self._pacer_due or now()-self._pacer_due > 2 then
            self:pauseTimedAdvance();return
        end
        local location,index = self:getLocation(),self.index
        self._pacer_automatic = true
        local ok = pcall(self.moveFocus,self,1)
        self._pacer_automatic = false
        if not ok or not self.enabled then self:pauseTimedAdvance();return end
        local changed = location ~= self:getLocation()
        if not changed and index == self.index then self:pauseTimedAdvance();return end
        self:pacerArm(changed,changed)
    end
    function Class:startTimedAdvance()
        self:start()
        if not self.enabled then return end
        self.pacer_running = true
        self._pacer_sample = nil
        -- The Start menu is closed before this is called. A next tick allows
        -- KOReader to remove its menu layer before the first visibility check.
        self:pacerArm(true,false)
    end
    function Class:onFocusReaderTimedToggle()
        if self.pacer_running then self:pauseTimedAdvance() else self:startTimedAdvance() end
        return true
    end
    function Class:setPacerSpeed(speed)
        self:pauseTimedAdvance()
        self.pacer_wpm = clamp(number(speed,200),80,450)
        self.pacer_learned_wpm = self.pacer_wpm
        self.settings:saveSetting("pacer_wpm",self.pacer_wpm)
        self.settings:saveSetting("pacer_learned_wpm",self.pacer_learned_wpm)
    end
    Class.init = function(self,...)
        local result = init(self,...)
        self.pacer_wpm = clamp(number(self.settings:readSetting("pacer_wpm"),200),80,450)
        self.pacer_learned_wpm = clamp(number(self.settings:readSetting("pacer_learned_wpm"),self.pacer_wpm),80,450)
        self.pacer_adaptive = self.settings:readSetting("pacer_adaptive") ~= false
        self.pacer_running = false
        self._pacer_callback = function() self:pacerTick() end
        -- Capture menu opening immediately, even if it closes before the
        -- scheduled step. Scope this wrapper to this ReaderUI instance.
        local menu = self.ui and self.ui.menu
        if menu and type(menu.onShowMenu) == "function" then
            self._pacer_menu,self._pacer_show_menu = menu,menu.onShowMenu
            self._pacer_menu_wrapper = function(controller,...)
                self:pauseTimedAdvance()
                return self._pacer_show_menu(controller,...)
            end
            menu.onShowMenu = self._pacer_menu_wrapper
        end
        return result
    end
    Class.start = function(self,...)
        local was_enabled = self.enabled
        local result = start(self,...)
        if self.enabled and not was_enabled then
            self._pacer_text = {}
            self._pacer_page_sample = nil
            -- Manual focus taps provide user-driven dwell samples.
            self:pacerBeginSample(true)
        end
        return result
    end
    Class.stop = function(self,...)
        self:pauseTimedAdvance()
        self._pacer_text = nil
        return stop(self,...)
    end
    Class.moveFocus = function(self,direction,...)
        local automatic = self._pacer_automatic
        local sample = self._pacer_sample
        local was_timed = self.pacer_running
        if not automatic then
            self:pauseTimedAdvance() -- A page-area tap immediately takes control.
            if not was_timed and self.pacer_adaptive and direction == 1 and sample
                and sample.location == self:getLocation() and sample.index == self.index and self:pacerVisible() then
                local learned,valid = Pacer.learn(self.pacer_learned_wpm,sample.words,now()-sample.at)
                if valid then
                    self.pacer_learned_wpm = learned
                    self.settings:saveSetting("pacer_learned_wpm",learned)
                end
            end
        end
        local location = self:getLocation()
        local result = move(self,direction,...)
        if not automatic then self:pacerBeginSample(location ~= self:getLocation()) end
        return result
    end
    local ready = Class.onReaderReady
    Class.onReaderReady = function(self,...)
        local result
        if ready then result = ready(self,...) end
        self:pacerObservePage()
        return result
    end
    local pageUpdate = Class.onPageUpdate
    Class.onPageUpdate = function(self,...)
        self._pacer_text = {}
        if self.enabled and not self._pacer_automatic and self:getLocation() ~= self.location then self:pauseTimedAdvance() end
        local result = pageUpdate(self,...)
        self:pacerObservePage()
        return result
    end
    Class.onPosUpdate = Class.onPageUpdate
    for _,event in ipairs({"onSuspend","onResume","onShowMenu","onShowConfigMenu","onScreenResize"}) do
        local original = Class[event]
        Class[event] = function(self,...)
            self:pauseTimedAdvance()
            self._pacer_text = {}
            if original then return original(self,...) end
        end
    end
    local close = Class.onCloseDocument
    Class.onCloseDocument = function(self,...)
        self:pauseTimedAdvance()
        if self._pacer_menu and self._pacer_menu.onShowMenu == self._pacer_menu_wrapper then
            self._pacer_menu.onShowMenu = self._pacer_show_menu
        end
        return close(self,...)
    end
    local menu = Class.addToMainMenu
    Class.addToMainMenu = function(self,items,...)
        menu(self,items,...)
        local speeds = {}
        for _i,speed in ipairs({120,160,200,240,280,320,400}) do
            local value = speed
            speeds[#speeds+1] = {text=tostring(value).._(" words/min"),
                checked_func=function() return self.pacer_wpm==value end,check_callback_closes_menu=true,keep_menu_open=true,
                callback=function(m) self:closeSettingsMenu(m);self:setPacerSpeed(value) end}
        end
        items.focusreader.sub_item_table[#items.focusreader.sub_item_table+1] = {
            text_func=function() return _("Automatic advance")..(self.pacer_running and _(" — running") or _(" — paused")) end,
            sub_item_table={
                {keep_menu_open=true,text_func=function() return self.pacer_running and _("Pause automatic advance") or _("Start automatic advance") end,
                    callback=function(m) self:closeSettingsMenu(m);self:onFocusReaderTimedToggle() end},
                {text_func=function() return _("Pace: ")..math.floor(self:pacerWPM()+0.5).._(" words/min") end,sub_item_table=speeds},
                {text=_("Learn pace from manual reading"),check_callback_closes_menu=true,checked_func=function() return self.pacer_adaptive end,
                    callback=function(m)
                        self:closeSettingsMenu(m);self:pauseTimedAdvance();self.pacer_adaptive=not self.pacer_adaptive
                        self.settings:saveSetting("pacer_adaptive",self.pacer_adaptive)
                    end},
                {text=_("Reset learned pace"),keep_menu_open=true,callback=function(m) self:closeSettingsMenu(m);self:setPacerSpeed(self.pacer_wpm) end},
                {text=_("How automatic pacing works"),keep_menu_open=true,callback=function(m)
                    self:closeSettingsMenu(m)
                    self:pauseTimedAdvance()
                    UI:show(require("ui/widget/infomessage"):new{text=_("Longer lines get more time. Manual forward taps in Focus Reader and normal forward page turns teach the pace. Brief skims, back taps, timer-driven steps, and long idle periods are ignored. Tap a page-turn area, open a menu, or sleep the device to pause. Restart automatic advance from this menu. Pace is an estimate, not eye tracking. No automatic start after reopening a book.")})
                end},
            },
        }
    end
end
return Pacer
