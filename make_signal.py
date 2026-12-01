"""Build Signal, an original turn-based PPU debug-TTY game, without a cross compiler."""
from pathlib import Path
import struct

TEXT, DATA = 0x10000, 0x20000
SAVE = "/dev_hdd0/home/00000001/savedata/SIGNAL01.dat"
# A byte is enough to resume any of the four puzzles or the ending.
PUZZLES = [
    ("Антенна", "Импульсы приходят парами. Какой сигнал следующий?", "··   —   ··   —   ··", "Длинный", "Два коротких", 1),
    ("Частота", "Частота удваивается на каждом шаге. Настройте приёмник.", "3   ·   6   ·   12   ·   ?", "18 МГц", "24 МГц", 2),
    ("Эхо", "Станция возвращает сигналы в обратном порядке. Выберите ответ.", "○   △   □", "□   △   ○", "△   ○   □", 1),
    ("Маяк", "Между вспышками проходит на одну секунду больше. Когда следующая?", "1   ·   3   ·   6   ·   10   ·   ?", "14 секунд", "15 секунд", 2),
]

def game_elf():
    words, labels, branches = [], {}, []
    data = bytearray(48)
    level, fd, count, key = 8, 12, 16, 24
    def blob(b):
        off = len(data)
        data.extend(b)
        return off
    path = blob(SAVE.encode() + b'\0')
    temp = blob((SAVE + '.tmp').encode() + b'\0')
    def form(op, rt, ra, n): words.append(op << 26 | rt << 21 | ra << 16 | (n & 0xffff))
    def li(r, n): form(14, r, 0, n)
    def ptr(r, off): form(14, r, 20, off)
    def load(r, off): form(32, r, 20, off)
    def byte(r, off): form(34, r, 20, off)
    def store(r, off): form(38, r, 20, off)
    def cmp(r, n): form(11, 0, r, n)
    def syscall(n):
        li(11,n)
        words.append(0x44000002)
    def label(name): labels[name] = len(words)
    def branch(to, cond='always'):
        branches.append((len(words),to,cond))
        words.append(0)
    def say(text):
        b = text.encode('utf-8')
        li(3,0); ptr(4,blob(b)); li(5,len(b)); ptr(6,count); syscall(403)
    def open_file(off, flags):
        ptr(3,off); li(4,flags); ptr(5,fd); li(6,0o600); li(7,0); li(8,0); syscall(801)
    def close_file(): load(3,fd); syscall(804)
    form(15,20,0,DATA >> 16)
    open_file(path,0)
    cmp(3,0); branch('show','ne')
    load(3,fd); ptr(4,level); li(5,1); ptr(6,count); syscall(802); close_file()
    byte(21,level); cmp(21,len(PUZZLES)); branch('show','le')
    li(21,0); store(21,level)
    label('show')
    byte(21,level)
    for i in range(len(PUZZLES)):
        cmp(21,i); branch('p'+str(i),'eq')
    say('\fСВЯЗЬ УСТАНОВЛЕНА\nМаяк на связи. Все четыре узла работают.\n\n1   Начать сначала\n2   Выйти\n')
    li(22,0); branch('input')
    for i,(title,question,pattern,a,b,right) in enumerate(PUZZLES):
        label('p'+str(i))
        say(f'\fУЗЕЛ {i+1} / 4     {title.upper()}\n{question}\n\n{pattern}\n\n1   {a}\n2   {b}\n')
        li(22,right); branch('input')
    label('input')
    li(3,0); ptr(4,key); li(5,1); ptr(6,count); syscall(402)
    load(7,count); cmp(7,0); branch('exit','eq')
    byte(7,key); cmp(7,ord('q')); branch('exit','eq')
    cmp(7,49); branch('input','lt'); cmp(7,50); branch('input','gt')
    cmp(22,0); branch('answer','ne')
    cmp(7,50); branch('exit','eq'); li(21,0); branch('save')
    label('answer')
    form(14,7,7,-48)
    words.append(31 << 26 | 7 << 16 | 22 << 11)  # cmpw r7,r22
    branch('correct','eq')
    say('Сигнал не совпал. Попробуйте другой ответ.\n'); branch('input')
    label('correct'); form(14,21,21,1)
    label('save')
    store(21,level)
    open_file(temp,0o1101)
    cmp(3,0); branch('saveError','ne')
    load(3,fd); ptr(4,level); li(5,1); ptr(6,count); syscall(803)
    form(14,23,3,0); close_file()
    cmp(23,0); branch('saveError','ne'); load(7,count+4); cmp(7,1); branch('saveError','ne')
    ptr(3,temp); ptr(4,path); syscall(812); cmp(3,0); branch('show','eq')
    label('saveError'); say('\fНе удалось сохранить уровень. Проверьте свободное место и права доступа.\n')
    label('exit'); words.append(0x4e800020)
    for index,name,cond in branches:
        jump=(labels[name]-index)*4
        codes={'eq':0x41820000,'ne':0x40820000,'lt':0x41800000,'gt':0x41810000,'le':0x40810000}
        words[index]=(0x48000000 | jump & 0x3fffffc) if cond=='always' else codes[cond] | jump & 0xfffc
    struct.pack_into('>II',data,0,TEXT,DATA)
    machine=struct.pack('>'+str(len(words))+'I',*words)
    assert len(machine)<4096 and len(data)<32768
    sh=(0x2000+len(data)+15)&~15
    elf=bytearray(sh+192)
    elf[:16]=b'\x7fELF\x02\x02\x01'+bytes(9)
    struct.pack_into('>HHIQQQIHHHHHH',elf,16,2,21,1,DATA,64,sh,0,64,56,2,64,3,0)
    for i,(offset,addr,part,flags) in enumerate([(0x1000,TEXT,machine,5),(0x2000,DATA,data,6)]):
        struct.pack_into('>IIQQQQQQ',elf,64+56*i,1,flags,offset,addr,addr,len(part),len(part),4096)
        elf[offset:offset+len(part)]=part
    for i,(offset,addr,size,flags) in enumerate([(0x2000,DATA,8,3),(0x1000,TEXT,len(machine),6)],1):
        struct.pack_into('>IIQQQQIIQQ',elf,sh+64*i,0,1,flags,addr,offset,size,0,0,4,0)
    return bytes(elf)

def install(folder):
    usr = folder / 'USRDIR'
    usr.mkdir(parents=True, exist_ok=True)
    (usr/'EBOOT.ELF').write_bytes(game_elf())
    keys, values, entries = bytearray(), bytearray(), bytearray()
    for k,v in [('TITLE','Сигнал'),('TITLE_ID','SIGN00001'),('APP_VER','01.00')]:
        b=v.encode()+b'\0'
        entries.extend(struct.pack('<HHIII',len(keys),0x204,len(b),len(b),len(values)))
        keys.extend(k.encode()+b'\0'); values.extend(b)
    keypos=20+len(entries)
    padding=bytes((-(keypos+len(keys)))%4)
    (folder/'PARAM.SFO').write_bytes(struct.pack('<4sIIII',b'\0PSF',0x101,keypos,keypos+len(keys)+len(padding),3)+entries+keys+padding+values)

if __name__ == '__main__':
    import sys
    install(Path(sys.argv[1]))
