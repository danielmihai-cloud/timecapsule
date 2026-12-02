import json


def lambda_handler(event, context):
    for record in event["Records"]:
        review = json.loads(record["body"])
        text = review.get("text", "")  # a review may have no text
        print(f'{review["id"]}: {review["rating"]}/5 {text[:20]}')
