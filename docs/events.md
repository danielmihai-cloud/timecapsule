# События TimeCapsule

События идут через тему Amazon SNS `timecapsule-dev-events`. Очередь `timecapsule-dev-mail` подписана на тему
и хранит события, пока их не заберёт Lambda-функция `timecapsule-dev-mailer`. Адрес темы приложение читает из
переменной окружения `EVENTS_TOPIC_ARN`.

Все события — JSON в UTF-8. Время — UTC в формате `YYYY-MM-DDTHH:MM:SSZ`.

## `capsule.sealed` — капсула запечатана

Публикует приложение (`app/Services/EventPublisher.php`) после сохранения капсулы. Пользователь получает ответ
сразу после публикации и не ждёт письма.

```json
{
  "event": "capsule.sealed",
  "version": 1,
  "eventId": "6f1c3b8e-5d0a-4c61-9d2e-2f6f0a4a7b11",
  "occurredAt": "2026-12-03T10:15:00Z",
  "capsuleId": 42,
  "userId": 7,
  "recipient": "friend@example.com",
  "title": "Letter to myself",
  "openAt": "2026-12-10T09:00:00Z"
}
```

Атрибут сообщения SNS: `event` = `capsule.sealed` (строка).

| Поле | Зачем нужно получателю |
| --- | --- |
| `event`, `version` | Какой это тип события и какой формат; по `version` получатель поймёт, что формат изменился |
| `eventId` | Уникальный номер события для журналов и поиска повторов |
| `occurredAt` | Когда событие произошло (время приложения, а не доставки) |
| `capsuleId`, `userId` | Для какой капсулы и чьё уведомление записать |
| `recipient` | Адрес, на который нужно отправить письмо |
| `title`, `openAt` | Текст письма: «Capsule "title" was sealed for you until …» |

В событие **не** передаются `message` капсулы и вложение (`file_path`, `file_name`): пока капсула запечатана, её
содержимое тайна, а события хранятся в очереди, журналах и приходят на почту подписчикам темы. Получатель берёт
из события только то, что нужно для письма, а остальное при необходимости прочтёт из базы по `capsuleId`.

## `capsule.opened` — капсулы открыты

Это не отдельное сообщение приложения: после каждого успешного запуска Lambda-функции `timecapsule-dev-opener`
служба Lambda сама отправляет в тему **запись о вызове** (назначение Lambda-функции для успешных вызовов). Поле
`responsePayload` содержит то, что вернула функция. Запись приходит раз в минуту, в том числе когда ни одна
капсула не открылась (`count` = 0). Атрибутов сообщения у записи нет, поэтому подписка с почтой фильтрует
тело сообщения (`FilterPolicyScope` = `MessageBody`).

```json
{
  "version": "1.0",
  "timestamp": "2026-12-10T09:00:03.412Z",
  "requestContext": {
    "requestId": "3c2d8f64-0b64-4d0b-8e44-9e0b1c5f4a10",
    "functionArn": "arn:aws:lambda:eu-central-1:<account-id>:function:timecapsule-dev-opener:$LATEST",
    "condition": "Success",
    "approximateInvokeCount": 1
  },
  "requestPayload": {},
  "responseContext": { "statusCode": 200, "executedVersion": "$LATEST" },
  "responsePayload": {
    "event": "capsule.opened",
    "version": 1,
    "count": 1,
    "capsules": [
      {
        "capsuleId": 42,
        "userId": 7,
        "title": "Letter to myself",
        "recipient": "friend@example.com"
      }
    ]
  }
}
```

Подписки на тему:

| Подписчик | Фильтр | Что получает |
| --- | --- | --- |
| Очередь `timecapsule-dev-mail` | нет | `capsule.sealed` и все записи `capsule.opened`, в том числе с `count` = 0 |
| Почта (SNS) | `{"responsePayload": {"count": [{"numeric": [">", 0]}]}}` по телу сообщения | Только записи, в которых открыта хотя бы одна капсула |

`timecapsule-dev-mailer` для записи вызова создаёт по одному уведомлению «Your capsule "…" is now open.» на каждую
капсулу из `responsePayload.capsules`; записи с `count` = 0 ничего не делают.
