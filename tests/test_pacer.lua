local checks=0
local function check(value,msg) assert(value,msg);checks=checks+1 end
local clock,queue,top=100,{},nil
local UI={}
function UI:scheduleIn(seconds,fn) queue[fn]=clock+seconds end
function UI:unschedule(fn) queue[fn]=nil end
function UI:getTopmostVisibleWidget() return top end
function UI:show(info) error(info.text) end
package.loaded['ui/uimanager']=UI
package.loaded.gettext=function(text) return text end
package.loaded['ui/time']={now=function() return clock end,to_s=function(value) return value end}
local path=(arg and arg[0] or 'tests/test_pacer.lua'):gsub('tests/test_pacer.lua$','focusreader.koplugin/pacer.lua')
local Pacer=dofile(path)
check(Pacer.wordUnits('A quick walk, before breakfast.')==5,'word units preserve attached punctuation')
check(Pacer.wordUnits('...   ')==0,'punctuation alone has no words')
check(Pacer.wordUnits('这是没有空格的中文阅读内容')>1,'dense text is not one word')
check(Pacer.seconds(20,200,false)>Pacer.seconds(5,200,false),'longer lines get more time')
check(Pacer.seconds(20,400,false)<Pacer.seconds(20,200,false),'faster target shortens delay')
check(Pacer.seconds(1,450,true)==0.4,'minimum word dwell bounds e-ink cadence')
local unchanged,valid=Pacer.learn(200,10,0.1);check(unchanged==200 and not valid,'skip rapid paging')
unchanged,valid=Pacer.learn(200,10,46);check(unchanged==200 and not valid,'skip idle dwell')
local learned=Pacer.learn(400,10,3);check(learned<400 and learned>=360,'bounded adaptation from manual dwell')
local stored={}
local Class={}
function Class:init()
 self.settings={readSetting=function(_,key) return stored[key] end,saveSetting=function(_,key,v) stored[key]=v end}
 self.enabled=false;self.supported=true;self.index=1;self.page=1;self.location=1;self.style='mask';self.step_mode='line';self.count=2
 self.ui={document={},menu={onShowMenu=function() self.menu_shown=true end}}
 self.view={dialog=self.ui}
 self.lines={};for i=1,6 do self.lines[i]={x=0,y=i*20,w=300,h=20} end
 function self.ui.document:getTextFromPositions(a,b)
  return {text='one two three four five six seven eight nine ten.'}
 end
end
function Class:getLocation() return self.page end
function Class:getFocusLineCount() return self.word_mode and 1 or self.count end
function Class:start() self.enabled=true end
function Class:stop() self.enabled=false end
function Class:moveFocus(direction)
 local limit=#self.lines-self:getFocusLineCount()+1
 if self.index+direction>limit then
  if self.page<2 then self.page=self.page+1;self.index=1;self:onPageUpdate() end
 elseif self.index+direction<1 then
  if self.page>1 then self.page=self.page-1;self.index=limit;self:onPageUpdate() end
 else self.index=self.index+direction end
 return true
end
function Class:onPageUpdate() self.location=self.page end
function Class:onScreenResize() self.resized=true end
function Class:onCloseDocument() self:stop();self.ui.document=nil end
function Class:addToMainMenu(items) items.focusreader={sub_item_table={}} end
function Class:closeSettingsMenu() end
Pacer.install(Class)
local function make()
 local p=setmetatable({},{__index=Class});p:init();top=p.ui;return p
end
local function tick(p,late)
 local due=assert(queue[p._pacer_callback],'timer expected');queue[p._pacer_callback]=nil
 clock=due+(late or 0);p._pacer_callback()
end
local p=make()
check(p.pacer_wpm==200 and p.pacer_adaptive and not p.pacer_running and next(queue)==nil,'safe defaults never start a timer')
p:startTimedAdvance()
check(p.enabled and p.pacer_running and queue[p._pacer_callback],'explicit start schedules automatic reading')
local initial_delay=queue[p._pacer_callback]-clock
check(initial_delay>6,'initial dwell covers the full two-line window')
local old_learned=p.pacer_learned_wpm
tick(p)
check(p.index==2 and p.pacer_running,'timer advances focus and re-arms')
check(queue[p._pacer_callback]-clock<initial_delay,'subsequent line scroll budgets only newly revealed text')
check(p.pacer_learned_wpm==old_learned,'automatic steps do not teach their own clock')
p:moveFocus(1)
check(p.index==3 and not p.pacer_running and queue[p._pacer_callback]==nil,'manual forward tap takes control and cancels timer')
p:setPacerSpeed(400);p:pacerBeginSample(false);clock=clock+3;p:moveFocus(1)
check(p.pacer_learned_wpm<400 and stored.pacer_learned_wpm==p.pacer_learned_wpm,'manual dwell updates persisted adaptive estimate')
local sample=p.pacer_learned_wpm;clock=clock+50;p:moveFocus(-1)
check(p.pacer_learned_wpm==sample,'backwards movement never trains speed')
p:startTimedAdvance();top={modal=true};local index=p.index;tick(p)
check(not p.pacer_running and p.index==index and not queue[p._pacer_callback],'modal blocks timer without hidden page turns')
top=p.ui;p:startTimedAdvance();tick(p,3)
check(not p.pacer_running and p.index==index,'late callback pauses instead of catching up')
p:startTimedAdvance();p.ui.menu:onShowMenu()
check(not p.pacer_running and not queue[p._pacer_callback] and p.menu_shown,'opening even a short-lived menu cancels schedule immediately')
p:startTimedAdvance();p:onSuspend();p:onResume()
check(not p.pacer_running and not queue[p._pacer_callback],'sleep and wake never auto-resume')
p:startTimedAdvance();p:onScreenResize()
check(p.resized and not p.pacer_running,'rotation pauses playback and delegates original resize')
p.index=5;p.page=1;p.location=1;p:startTimedAdvance();tick(p)
check(p.page==2 and p.index==1 and p.pacer_running,'automatic boundary turns to next page')
local nw,ns,nmode=p:pacerBudget(true)
check(math.abs(queue[p._pacer_callback]-clock-(Pacer.seconds(nw,p:pacerWPM(),nmode,ns)+0.7))<0.001,'new page receives its window dwell plus rendering grace')
p.index=5;tick(p)
check(not p.pacer_running and not queue[p._pacer_callback],'end of document stops rather than looping')
p:startTimedAdvance();p.ui.highlight={hold_pos={x=1}};local i=p.index;tick(p)
check(not p.pacer_running and p.index==i,'text selection pauses timed navigation')
p.ui.highlight=nil;p.index=1;p:startTimedAdvance()
local wrapper=p.ui.menu.onShowMenu;p:onCloseDocument()
check(not p.pacer_running and not queue[p._pacer_callback] and p.ui.menu.onShowMenu~=wrapper,'document close cancels task and restores instance menu hook')
stored.pacer_wpm='bad';stored.pacer_learned_wpm=math.huge
p=make();check(p.pacer_wpm==200 and p.pacer_learned_wpm==200 and not p.pacer_running,'invalid preferences cannot schedule unsafe intervals')
p.words={{word_text='Hello',x=1,y=1,w=20,h=20},{word_text='world.',x=25,y=1,w=20,h=20}};p.word_mode=true;p.style='color'
local words,_,wordmode=p:pacerBudget(true)
check(words==1 and wordmode,'word mode times exactly the current word')
p.word_mode=false;p.style='mask';p.ui.document.getTextFromPositions=function() error('no text') end
p._pacer_text={};local n=p:pacerBudget(true);check(n>0 and n<=50,'unsupported text extraction uses bounded geometric estimates')
p:startTimedAdvance();p.moveFocus=function() error('renderer failed') end;tick(p)
check(not p.pacer_running and not queue[p._pacer_callback],'renderer error cancels timer')
local items={};Class.addToMainMenu(p,items)
check(#items.focusreader.sub_item_table==1 and #items.focusreader.sub_item_table[1].sub_item_table==5,'automatic controls are accessible through touch menus')
-- Passive manual-page timing learns from page length before timed mode starts.
p=make();p:setPacerSpeed(400);p.view.getCurrentPageLineWordCounts=function() return 20,200 end
p:onReaderReady();local initial=p.pacer_learned_wpm
clock=clock+60;p.page=2;p:onPageUpdate()
check(p.pacer_learned_wpm<initial and p.pacer_learned_wpm>=initial*0.9,'one-minute manual page dwell teaches a bounded pace from word count')
local value=p.pacer_learned_wpm
clock=clock+1;p.page=3;p:onPageUpdate()
check(p.pacer_learned_wpm==value,'rapid page skims are ignored')
p.ui.menu:onShowMenu();clock=clock+60;p.page=4;p:onPageUpdate()
check(p.pacer_learned_wpm==value,'menu time is never included in page dwell')
clock=clock+301;p.page=5;p:onPageUpdate()
check(p.pacer_learned_wpm==value,'long idle page dwell is excluded')
clock=clock+60;p.page=4;p:onPageUpdate()
check(p.pacer_learned_wpm==value,'backwards pages are not learning samples')
print('PASS: '..checks..' timed pacing, adaptation and lifecycle checks')
