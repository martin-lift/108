# Учителски ключове по Програмиране, 11. клас

Ключове към новите варианти на контролните работи 16, 30, 44, 58 и 71 и заключителната задача в урок 72. Това са учителски материали; в ученическите страници няма връзка към ключовете. Хранилището е публично, затова ключовете не трябва да се приемат за поверителни изпитни материали.

## Организация и общо оценяване

Контролна 16: 40 минути, писмена работа без калкулатор и компютър. Останалите: 80 минути; 25 минути за писмена теория/проследяване и 55 за програмиране и тестове. Всяка контролна е 30 точки. Програмните задачи се решават на един избран език: C# е основен, а Python е алтернатива. Всички програмни точки се получават за едно коректно решение; не се изисква втора реализация. Основната среда е .NET Fiddle за C#, а Programiz е алтернатива за Python, без изискване за акаунти. Не оценявайте създаване на локален проект или файл в тези контролни; събирайте кода и резултатите в определеното място за предаване. В .NET Fiddle изберете Console, съвременен .NET компилатор и Auto Run: No; заменяйте цялото съдържание на редактора с всеки отделен пример. При вход подавайте всеки ред в интерактивната конзола.

Давайте точки за показано умение и частично решение. Не санкционирайте повторно една начална сметна грешка, ако следващите стъпки правилно използват получения резултат. При единична синтактична грешка запазвайте точките за правилния алгоритъм; точките за изпълним код и точен изход зависят от съответния критерий. Приемайте различни коректни решения. Обосновка или тест, които липсват, не получават точките за обосновка/тест дори при верен резултат. Посоченото време е планирано за два учебни часа при програмните контролни и трябва да се оцени след реално провеждане.

## Контролна 16 — бройни системи

| Задача | Отговор и критерий | Точки |
|---|---|---:|
| 1 | Основа 2 и цифри 0,1 — 1; A е 10 — 1; 10₂=2₁₀ и 10₁₆=16₁₀ с обяснение на основата — 2 | 4 |
| 2 | 101011₂=32+8+2+1=43; 54₁₀=110110₂. За всяка: метод — 1, резултат — 1 | 4 |
| 3 | 3E₁₆=62₁₀; 186₁₀=BA₁₆. За всяка: метод — 1, резултат — 1 | 4 |
| 4 | C5₁₆=1100 0101₂; 1101101₂=0110 1101₂=6D₁₆. За всяка: групиране — 1, резултат — 1 | 4 |
| 5 | 1110₂+0101₂=10011₂; 11010₂−00111₂=10011₂; 4C₁₆+3F₁₆=8B₁₆; 83₁₆−3D₁₆=46₁₆. По 0.5 за разрядни действия и 0.5 за резултат | 4 |
| 6 | −3: 0011→1100→1101 — 2; 1101 е 13 без знак и −3 в допълнителен код — 1; +6+3=9 е извън −8…7 — 1 | 4 |
| 7 | 00010101→00101010, 21→42 — 1; надясно с 2: 00000101, частно 5, остатък 1 — 2; 10000000→00000000 в 8 бита с обяснена загуба — 1 | 4 |
| 8 | 46₁₀=2E₁₆, проверка 2×16+14 — 1; 0010 1110₂, проверка 32+8+4+2 — 1 | 2 |

## Контролна 30 — променливи, типове и аритметика

1. Брой: int/int; дробна дължина: float/double — 1 т.; кодът е str/string и запазва нулите — 1; True/true — 1; входът е текст и се преобразува с int/int.Parse — 1.
2. Състояния: x=9; после y=4; после x=13,y=4; после x=13,y=9. Изход: 13 и 9. Крайни стойности — 2, последователно проследяване — 2.
3. Изразите дават 9 и 51 — общо 2; 11/2 е 5.5 в Python и 5 в C#, а 11.0/2 дава 5.5 в C# — общо 2.
4. 246=24×10+6: частно 24, остатък 6 и проверка — 2. Единици n%10; десетици (n//10)%10 в Python и (n/10)%10 в C# — 2, по 1 за всяка цифра с правилни езикови варианти.
5. Общо 8 т. за избрания език: вход/типове — 2; начална сума — 2; отстъпка и крайна сума — 2; надписи и два дробни знака — 2. За 5 билета по 8.40 и 15%: 42.00, 6.30, 35.70.
6. За всяка поправка: причина — 1, поправка — 1. Използвай (9+4)/2.0 → 6.5; преизчисли total след промяна на quantity; използвай float/double.Parse за текст с дробна част.


### Примерно решение: 30 — билети

```csharp
using System;
using System.Globalization;

int quantity = int.Parse(Console.ReadLine() ?? "");
double unitPrice = double.Parse(Console.ReadLine() ?? "", NumberStyles.Float, CultureInfo.InvariantCulture);
double percent = double.Parse(Console.ReadLine() ?? "", NumberStyles.Float, CultureInfo.InvariantCulture);
double subtotal = quantity * unitPrice;
double discount = subtotal * percent / 100.0;
double finalTotal = subtotal - discount;
Console.WriteLine("Преди: " + subtotal.ToString("F2", CultureInfo.InvariantCulture));
Console.WriteLine("Отстъпка: " + discount.ToString("F2", CultureInfo.InvariantCulture));
Console.WriteLine("За плащане: " + finalTotal.ToString("F2", CultureInfo.InvariantCulture));
```

```python
quantity = int(input())
unit_price = float(input())
percent = float(input())
subtotal = quantity * unit_price
discount = subtotal * percent / 100
final_total = subtotal - discount
print('Преди:', format(subtotal, '.2f'))
print('Отстъпка:', format(discount, '.2f'))
print('За плащане:', format(final_total, '.2f'))
```

## Контролна 44 — условни конструкции

1. При x=10: първият израз е True, вторият False. За всеки: правилен запис на избрания език — 1 т., резултат с причина — 1.
2. n=15: n>=12 е True → A; n%3==0 е True → B. Изход A и B — 2; проверки — 2; обяснение, че двете if са независими, а else принадлежи на втората — 2.
3. Общо 12 т. за избрания език: вход — 2; отхвърляне на отрицателен брой — 2; диапазони — 4; обща цена — 2; изход — 2. Цената е за всички бройки, а не прогресивна тарифа.
4. Меню 1 за четност, 2 за знак, 0 за край — 2; default/case _ за непознат номер с обяснение — 2.
5. По 1 т. за тест с вход, резултат и причина. Например −1 → Невалиден брой; 7 → 42; 8 → 40; 16 → 64. Други смислени тестове се приемат; допълнително полезни са 0 и 15.


### Примерно решение: 44 — цена по диапазон

```csharp
using System;
using System.Globalization;

int n = int.Parse(Console.ReadLine() ?? "");
if (n < 0) { Console.WriteLine("Невалиден брой"); }
else if (n < 8) { Console.WriteLine(n * 6); }
else if (n < 16) { Console.WriteLine(n * 5); }
else { Console.WriteLine(n * 4); }
```

```python
n = int(input())
if n < 0:
    print('Невалиден брой')
elif n < 8:
    print(n * 6)
elif n < 16:
    print(n * 5)
else:
    print(n * 4)
```

## Контролна 58 — цикли

1. Начало, условие, тяло, промяна: по 1 т. за смислено обяснение с пример.
2. Броячът приема 2,3,4,5,6. След съответните итерации (total,count): (0,0), (3,1), (3,1), (8,2), (8,2). Таблица — 4; изход 8 и 2 — 2.
3. Общо 12 т. за избрания език: вход/цикъл — 4; сума и брой на нечетните — 4; проверка и изход — 4. За нечетност използвай остатък !=0, за да включиш отрицателните нечетни и в двата езика.
4. Точно n входа: for, четене в тялото — 2. До −1: while, първо четене преди проверката и ново в края, сигналът не се обработва — 2. Приемат се и други коректни модели с обяснен край.
5. По 1 т. за тест и очакване: n=0 → 0,0,Няма нечетни; [2,4,0] → същото; [−3] → −3,1,−3.00; [−3,2,5,0] → 2,2,1.00.


### Примерно решение: 58 — средно на нечетните

```csharp
using System;
using System.Globalization;

int n = int.Parse(Console.ReadLine() ?? "");
int total = 0;
int count = 0;
for (int i = 0; i < n; i = i + 1)
{
    int value = int.Parse(Console.ReadLine() ?? "");
    if (value % 2 != 0) { total = total + value; count = count + 1; }
}
Console.WriteLine(total);
Console.WriteLine(count);
if (count == 0) { Console.WriteLine("Няма нечетни"); }
else { Console.WriteLine((total * 1.0 / count).ToString("F2", CultureInfo.InvariantCulture)); }
```

```python
n = int(input())
total = 0
count = 0
for i in range(n):
    value = int(input())
    if value % 2 != 0:
        total = total + value
        count = count + 1
print(total)
print(count)
if count == 0:
    print('Няма нечетни')
else:
    print(format(total / count, '.2f'))
```

## Контролна 71 — масиви и списъци

1. [7,4,8,4]: дължина 4; първи индекс 0; последен 3; стойност на индекс 2 е 8. По 0.5 за тези четири отговора; 2 за обяснение на допустимите индекси 0…n−1.
2. count след итерациите: 1,1,2. Крайна структура [4,7,4]; изход 2,4,7,4 на отделни редове. Изход — 2; структура — 1; брояч по итерации — 2; обяснение за замяна по индекс — 1.
3. Общо 12 т. за избрания език: вход/подготовка — 2; първо срещане — 4; проверка и замяна — 4; изход — 2.
4. Двоично търсене е приложимо за [1,3,7,9], а не за неподредения пример: 2; low>high означава празен участък и липса: 1; основният вариант не гарантира първо срещане: 1.
5. По 1 т. за пълен тест: target=6,replacement=4 → [4,2,6,9], индекс 0; 9→1 → [6,2,6,1], индекс 3; 7→0 → без промяна и съобщение; 6→6 → без видима промяна, но успешен индекс 0. Първият и четвъртият тест проверяват повторенията.


### Примерно решение: 71 — първо срещане и замяна

```csharp
using System;
using System.Globalization;

int[] values = new int[] { 6, 2, 6, 9 };
int target = int.Parse(Console.ReadLine() ?? "");
int replacement = int.Parse(Console.ReadLine() ?? "");
int position = -1;
for (int i = 0; i < values.Length; i = i + 1)
{
    if (values[i] == target) { position = i; break; }
}
if (position == -1) { Console.WriteLine("Не е намерено"); }
else { values[position] = replacement; Console.WriteLine("Индекс: " + position); }
foreach (int value in values) { Console.WriteLine(value); }
```

```python
values = [6, 2, 6, 9]
target = int(input())
replacement = int(input())
position = -1
for i in range(len(values)):
    if values[i] == target:
        position = i
        break
if position == -1:
    print('Не е намерено')
else:
    values[position] = replacement
    print('Индекс:', position)
for value in values:
    print(value)
```

## Урок 72 — заключителна задача

Това е обобщителна практика със самооценка, без нова задължителна точкова скала. Проверявайте входните ограничения, празния случай, обобщенията преди замяната и първото съвпадение.

```csharp
using System;
using System.Globalization;
int n = int.Parse(Console.ReadLine() ?? "");
if (n < 0 || n > 7) { Console.WriteLine("Невалидни данни"); }
else
{
    int[] values = new int[n];
    bool valid = true;
    for (int i = 0; i < n; i = i + 1)
    {
        values[i] = int.Parse(Console.ReadLine() ?? "");
        if (values[i] < -50 || values[i] > 50) { valid = false; }
    }
    int threshold = int.Parse(Console.ReadLine() ?? "");
    if (threshold < -50 || threshold > 50) { valid = false; }
    if (!valid) { Console.WriteLine("Невалидни данни"); }
    else
    {
        Console.WriteLine("Брой: " + n);
        if (n == 0) { Console.WriteLine("Няма измервания"); }
        else
        {
            int total = 0;
            int minimum = values[0];
            int maximum = values[0];
            foreach (int value in values)
            {
                total = total + value;
                if (value < minimum) { minimum = value; }
                if (value > maximum) { maximum = value; }
            }
            Console.WriteLine("Сума: " + total);
            Console.WriteLine("Средно: " + (total * 1.0 / n).ToString("F2", CultureInfo.InvariantCulture));
            Console.WriteLine("Минимум: " + minimum);
            Console.WriteLine("Максимум: " + maximum);
        }
        int position = -1;
        for (int i = 0; i < values.Length; i = i + 1)
        {
            if (values[i] >= threshold) { position = i; break; }
        }
        Console.WriteLine("Индекс: " + position);
        if (position != -1) { values[position] = 0; }
        Console.WriteLine("След промяната:");
        foreach (int value in values) { Console.WriteLine(value); }
    }
}
```

```python
n = int(input())
if n < 0 or n > 7:
    print("Невалидни данни")
else:
    values = []
    valid = True
    for i in range(n):
        value = int(input())
        values.append(value)
        if value < -50 or value > 50:
            valid = False
    threshold = int(input())
    if threshold < -50 or threshold > 50:
        valid = False
    if not valid:
        print("Невалидни данни")
    else:
        print("Брой:", n)
        if n == 0:
            print("Няма измервания")
        else:
            total = 0
            minimum = values[0]
            maximum = values[0]
            for value in values:
                total = total + value
                if value < minimum:
                    minimum = value
                if value > maximum:
                    maximum = value
            print("Сума:", total)
            print("Средно:", format(total / n, ".2f"))
            print("Минимум:", minimum)
            print("Максимум:", maximum)
        position = -1
        for i in range(len(values)):
            if values[i] >= threshold:
                position = i
                break
        print("Индекс:", position)
        if position != -1:
            values[position] = 0
        print("След промяната:")
        for value in values:
            print(value)
```
