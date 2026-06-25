#!/usr/bin/env python3
import argparse
import html
import json
import re
import time
from datetime import datetime, timezone, timedelta
from pathlib import Path

import requests

FEATURES = {
    "rweb_video_screen_enabled": True,
    "rweb_cashtags_enabled": True,
    "profile_label_improvements_pcf_label_in_post_enabled": True,
    "responsive_web_profile_redirect_enabled": True,
    "rweb_tipjar_consumption_enabled": True,
    "responsive_web_graphql_exclude_directive_enabled": True,
    "verified_phone_label_enabled": False,
    "creator_subscriptions_tweet_preview_api_enabled": True,
    "responsive_web_graphql_timeline_navigation_enabled": True,
    "responsive_web_graphql_skip_user_profile_image_extensions_enabled": False,
    "premium_content_api_read_enabled": False,
    "communities_web_enable_tweet_community_results_fetch": True,
    "c9s_tweet_anatomy_moderator_badge_enabled": True,
    "responsive_web_grok_analyze_button_fetch_trends_enabled": False,
    "responsive_web_grok_analyze_post_followups_enabled": True,
    "rweb_cashtags_composer_attachment_enabled": True,
    "responsive_web_jetfuel_frame": False,
    "responsive_web_grok_share_attachment_enabled": True,
    "responsive_web_grok_annotations_enabled": True,
    "articles_preview_enabled": True,
    "responsive_web_edit_tweet_api_enabled": True,
    "rweb_conversational_replies_downvote_enabled": True,
    "graphql_is_translatable_rweb_tweet_is_translatable_enabled": True,
    "view_counts_everywhere_api_enabled": True,
    "longform_notetweets_consumption_enabled": True,
    "responsive_web_twitter_article_tweet_consumption_enabled": True,
    "content_disclosure_indicator_enabled": True,
    "content_disclosure_ai_generated_indicator_enabled": True,
    "tweet_awards_web_tipping_enabled": False,
    "responsive_web_grok_show_grok_translated_post": False,
    "responsive_web_grok_analysis_button_from_backend": False,
    "post_ctas_fetch_enabled": True,
    "creator_subscriptions_quote_tweet_preview_enabled": False,
    "freedom_of_speech_not_reach_fetch_enabled": True,
    "standardized_nudges_misinfo": True,
    "tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled": True,
    "longform_notetweets_rich_text_read_enabled": True,
    "longform_notetweets_inline_media_enabled": True,
    "responsive_web_grok_image_annotation_enabled": True,
    "responsive_web_grok_imagine_annotation_enabled": True,
    "responsive_web_grok_community_note_auto_translation_is_enabled": True,
    "responsive_web_enhance_cards_enabled": False,
}
FIELD_TOGGLES = {
    "withPayments": False,
    "withAuxiliaryUserLabels": False,
    "withArticleRichContentState": False,
    "withArticlePlainText": False,
    "withArticleSummaryText": False,
    "withArticleVoiceOver": False,
    "withGrokAnalyze": False,
    "withDisallowedReplyControls": False,
}

USER_BY_SCREEN_NAME_ID = "IGgvgiOx4QZndDHuD3x9TQ"
USER_TWEETS_ID = "PNd0vlufvrcIwrAnBYKE9g"
SINCE = None
UNTIL = None
LOOKBACK_DAYS = None
CACHE_VERSION = 2
DEFAULT_COOKIE_FILE = Path('./workdir/x_cookie_header.txt')


def parse_args():
    parser = argparse.ArgumentParser(description='Collect recent public X/Twitter posts for handles in a Markdown/text file.')
    parser.add_argument('--input', default='./workdir/handles.md', help='File containing @handles, default: ./workdir/handles.md')
    parser.add_argument('--out-dir', default=None, help='Output directory, default: input file directory')
    parser.add_argument('--days', type=float, default=3, help='Lookback window in days, default: 3')
    parser.add_argument('--prefix', default='x_recent_posts', help='Output filename prefix')
    parser.add_argument('--force', action='store_true', help='Ignore existing JSON cache and refetch all accounts')
    parser.add_argument('--max-pages', type=int, default=4, help='Max timeline pages per account, default: 4')
    parser.add_argument('--sleep', type=float, default=1.5, help='Sleep seconds between accounts, default: 1.5')
    parser.add_argument('--retry-wait', type=float, default=180, help='Wait seconds after rate limit, default: 180')
    parser.add_argument('--cookie-file', default=str(DEFAULT_COOKIE_FILE), help='File containing an authenticated X Cookie header. Defaults to ./workdir/x_cookie_header.txt when present; use empty string to force guest mode.')
    return parser.parse_args()


def parse_handles(input_path):
    text = Path(input_path).read_text()
    handles = []
    seen = set()
    for m in re.finditer(r'@([A-Za-z0-9_\\]+)', text):
        h = m.group(1).replace('\\_', '_')
        key = h.lower()
        if key not in seen:
            seen.add(key)
            handles.append(h)
    return handles


def web_scripts(session):
    html_text = session.get('https://x.com/', timeout=30).text
    return re.findall(r'https://abs\.twimg\.com/responsive-web/client-web/[^"\\]+\.js', html_text)


def get_bearer_and_query_ids(session):
    global USER_BY_SCREEN_NAME_ID, USER_TWEETS_ID
    bearer = None
    found = {}
    patterns = {
        'UserByScreenName': [
            r'queryId:"([A-Za-z0-9_-]+)",operationName:"UserByScreenName"',
            r'operationName:"UserByScreenName",queryId:"([A-Za-z0-9_-]+)"',
            r'"queryId":"([A-Za-z0-9_-]+)","operationName":"UserByScreenName"',
            r'"operationName":"UserByScreenName","queryId":"([A-Za-z0-9_-]+)"',
        ],
        'UserTweets': [
            r'queryId:"([A-Za-z0-9_-]+)",operationName:"UserTweets"',
            r'operationName:"UserTweets",queryId:"([A-Za-z0-9_-]+)"',
            r'"queryId":"([A-Za-z0-9_-]+)","operationName":"UserTweets"',
            r'"operationName":"UserTweets","queryId":"([A-Za-z0-9_-]+)"',
        ],
    }
    for url in web_scripts(session)[:30]:
        js = session.get(url, timeout=30).text
        if bearer is None:
            m = re.search(r'Bearer ([A-Za-z0-9%._\-]+)', js)
            if m:
                bearer = 'Bearer ' + m.group(1)
        for name, pats in patterns.items():
            if name in found:
                continue
            for pat in pats:
                m = re.search(pat, js)
                if m:
                    found[name] = m.group(1)
                    break
    if found.get('UserByScreenName'):
        USER_BY_SCREEN_NAME_ID = found['UserByScreenName']
    if found.get('UserTweets'):
        USER_TWEETS_ID = found['UserTweets']
    if bearer:
        return bearer
    return 'Bearer AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejR0tfUzgNxxV0Lw4WLH8%3D9v0YnbRFBuRocYbs0w1qZrKLG0V0eH1M5gJYhS3AU0YECdYt62'


def parse_cookie_header(cookie):
    values = {}
    for part in cookie.split(';'):
        if '=' not in part:
            continue
        k, v = part.strip().split('=', 1)
        values[k] = v
    return values


def setup_session(cookie_file=None):
    s = requests.Session()
    s.headers.update({
        'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36',
        'Accept': '*/*',
        'Accept-Language': 'en-US,en;q=0.9',
        'Referer': 'https://x.com/',
        'Origin': 'https://x.com',
    })
    cookie = None
    cookie_path = Path(cookie_file).expanduser() if cookie_file else None
    if cookie_path and cookie_path.exists():
        cookie = cookie_path.read_text().strip()
    if cookie:
        cookie_values = parse_cookie_header(cookie)
        s.headers.update({
            'Cookie': cookie,
            'x-csrf-token': cookie_values.get('ct0', ''),
            'x-twitter-auth-type': 'OAuth2Session',
        })
    bearer = get_bearer_and_query_ids(s)
    s.headers.update({'authorization': bearer})
    if cookie:
        s.headers.update({'x-twitter-active-user': 'yes', 'x-twitter-client-language': 'en'})
        s.authenticated = True
        return s
    r = s.post('https://api.x.com/1.1/guest/activate.json', timeout=30)
    r.raise_for_status()
    guest = r.json()['guest_token']
    s.headers.update({'x-guest-token': guest, 'x-twitter-active-user': 'yes', 'x-twitter-client-language': 'en'})
    s.authenticated = False
    return s


def gql_get(session, query_id, name, variables):
    params = {
        'variables': json.dumps(variables, separators=(',', ':')),
        'features': json.dumps(FEATURES, separators=(',', ':')),
    }
    if name == 'UserTweets':
        params['fieldToggles'] = json.dumps(FIELD_TOGGLES, separators=(',', ':'))
    url = f'https://x.com/i/api/graphql/{query_id}/{name}'
    r = session.get(url, params=params, timeout=40)
    if r.status_code == 429:
        raise RuntimeError('rate_limited')
    r.raise_for_status()
    return r.json()


def resolve_user(session, handle):
    variables = {'screen_name': handle, 'withSafetyModeUserFields': True}
    data = gql_get(session, USER_BY_SCREEN_NAME_ID, 'UserByScreenName', variables)
    result = data.get('data', {}).get('user', {}).get('result')
    if not result or result.get('__typename') != 'User':
        return None
    return result.get('rest_id')


def iter_entries(obj):
    if isinstance(obj, dict):
        if obj.get('entryId') and 'content' in obj:
            yield obj
        for v in obj.values():
            yield from iter_entries(v)
    elif isinstance(obj, list):
        for v in obj:
            yield from iter_entries(v)


def unwrap_tweet_result(result):
    if isinstance(result, dict) and result.get('__typename') == 'TweetWithVisibilityResults':
        return result.get('tweet')
    return result if isinstance(result, dict) else None


def unwrap_tweet(result):
    result = unwrap_tweet_result(result)
    if result and result.get('__typename') == 'Tweet':
        return result
    return None


def extract_tweet_from_entry(entry):
    content = entry.get('content', {})
    item = content.get('itemContent') or content.get('content', {}).get('itemContent')
    if not item:
        for it in content.get('items') or []:
            item = it.get('item', {}).get('itemContent')
            tw = unwrap_tweet((item or {}).get('tweet_results', {}).get('result'))
            if tw:
                return tw
        return None
    return unwrap_tweet(item.get('tweet_results', {}).get('result'))


def extract_cursor(entry):
    content = entry.get('content', {})
    if content.get('cursorType') == 'Bottom':
        return content.get('value')
    return None


def parse_date(s):
    return datetime.strptime(s, '%a %b %d %H:%M:%S %z %Y').astimezone(timezone.utc)


def tweet_author_screen_name(tweet):
    user = tweet.get('core', {}).get('user_results', {}).get('result', {})
    return user.get('legacy', {}).get('screen_name') or user.get('screen_name')


def full_tweet_text(tweet):
    legacy = tweet.get('legacy', {})
    retweeted = unwrap_tweet_result(legacy.get('retweeted_status_result', {}).get('result'))
    if retweeted:
        author = tweet_author_screen_name(retweeted)
        prefix = f'RT @{author}: ' if author else 'RT: '
        return prefix + full_tweet_text(retweeted)
    quoted = unwrap_tweet_result(tweet.get('quoted_status_result', {}).get('result'))
    note = tweet.get('note_tweet', {}).get('note_tweet_results', {}).get('result', {})
    text = note.get('text') or legacy.get('full_text') or legacy.get('text') or ''
    text = html.unescape(text)
    if quoted:
        q_author = tweet_author_screen_name(quoted)
        q_url = f"https://x.com/{q_author}/status/{quoted.get('rest_id')}" if q_author and quoted.get('rest_id') else ''
        if q_url and q_url not in text:
            text = text.rstrip() + '\n\nQuoted: ' + q_url
    return text


def tweet_record(handle, tweet):
    legacy = tweet.get('legacy', {})
    tid = tweet.get('rest_id')
    created = legacy.get('created_at')
    dt = parse_date(created) if created else None
    entities = legacy.get('entities', {})
    urls = [u.get('expanded_url') or u.get('url') for u in entities.get('urls', []) or []]
    media = [m.get('media_url_https') or m.get('expanded_url') for m in entities.get('media', []) or []]
    return {
        'id': tid,
        'created_at': dt.isoformat() if dt else created,
        'text': full_tweet_text(tweet),
        'url': f'https://x.com/{handle}/status/{tid}' if tid else '',
        'favorite_count': legacy.get('favorite_count'),
        'retweet_count': legacy.get('retweet_count'),
        'reply_count': legacy.get('reply_count'),
        'quote_count': legacy.get('quote_count'),
        'links': [x for x in urls if x],
        'media': [x for x in media if x],
    }


def fetch_recent_for_handle(session, handle, max_pages):
    user_id = resolve_user(session, handle)
    if not user_id:
        return {'handle': handle, 'status': 'user_not_found_or_unavailable', 'posts': []}
    posts = []
    seen_ids = set()
    cursor = None
    pages = 0
    while pages < max_pages:
        variables = {
            'userId': user_id,
            'count': 40,
            'includePromotedContent': False,
            'withQuickPromoteEligibilityTweetFields': False,
            'withVoice': True,
            'withV2Timeline': True,
        }
        if cursor:
            variables['cursor'] = cursor
        data = gql_get(session, USER_TWEETS_ID, 'UserTweets', variables)
        pages += 1
        next_cursor = None
        for entry in iter_entries(data):
            c = extract_cursor(entry)
            if c:
                next_cursor = c
            tw = extract_tweet_from_entry(entry)
            if not tw:
                continue
            rec = tweet_record(handle, tw)
            if not rec['id'] or rec['id'] in seen_ids:
                continue
            seen_ids.add(rec['id'])
            try:
                dt = datetime.fromisoformat(rec['created_at'])
            except Exception:
                continue
            if SINCE <= dt <= UNTIL:
                posts.append(rec)
        if not next_cursor or next_cursor == cursor:
            break
        cursor = next_cursor
        time.sleep(0.4)
    posts.sort(key=lambda x: x['created_at'], reverse=True)
    return {'handle': handle, 'status': 'ok', 'posts': posts}


def md_escape(text):
    return text.replace('\r', '').strip()


def cache_matches_window(payload):
    if not isinstance(payload, dict):
        return False
    meta = payload.get('meta') or {}
    if meta.get('cache_version') != CACHE_VERSION:
        return False
    if meta.get('since') != SINCE.isoformat() or meta.get('until') != UNTIL.isoformat():
        return False
    return isinstance(payload.get('results'), list)


def filter_posts_to_window(result):
    filtered = dict(result)
    posts = []
    for rec in result.get('posts', []) or []:
        try:
            dt = datetime.fromisoformat(rec.get('created_at', ''))
        except Exception:
            continue
        if SINCE <= dt <= UNTIL:
            posts.append(rec)
    filtered['posts'] = posts
    return filtered


def cache_payload(results):
    return {
        'meta': {
            'cache_version': CACHE_VERSION,
            'since': SINCE.isoformat(),
            'until': UNTIL.isoformat(),
            'lookback_days': LOOKBACK_DAYS,
            'generated_at': datetime.now().astimezone().isoformat(timespec='seconds'),
        },
        'results': results,
    }


def write_markdown(results, out_md):
    total_posts = sum(len(r.get('posts', [])) for r in results)
    ok = sum(1 for r in results if r.get('status') == 'ok')
    lines = [
        f'# X 账号近 {LOOKBACK_DAYS:g} 天发帖汇总',
        '',
        f'- 统计窗口：{SINCE.isoformat()} 至 {UNTIL.isoformat()}',
        f'- 账号数：{len(results)}',
        f'- 成功访问账号：{ok}',
        f'- 收录帖子数：{total_posts}',
        f'- 生成时间：{datetime.now().astimezone().isoformat(timespec="seconds")}',
        '',
        '> 注：数据来自 X 公开 Web GraphQL guest 访问；受登录墙、限流、账号保护/暂停、X 接口变化影响，可能不完整。长帖优先取 note_tweet 完整正文，转推会展开原帖正文。',
        '',
    ]
    for r in results:
        handle = r['handle']
        posts = r.get('posts', [])
        status = r.get('status')
        lines += [f'## @{handle}', '']
        if status != 'ok':
            lines.append(f'- 状态：{status}')
            if r.get('error'):
                lines.append(f'- 错误：`{r["error"]}`')
            lines.append('')
            continue
        if not posts:
            lines += [f'- 近 {LOOKBACK_DAYS:g} 天未抓到公开发帖。', '']
            continue
        for p in posts:
            lines += [f"### {p['created_at']} · [原帖]({p['url']})", '', md_escape(p['text']), '']
            metrics = []
            for k, label in [('reply_count','回复'),('retweet_count','转发'),('quote_count','引用'),('favorite_count','喜欢')]:
                if p.get(k) is not None:
                    metrics.append(f"{label} {p[k]}")
            if metrics:
                lines.append('- 互动：' + ' / '.join(metrics))
            if p.get('links'):
                lines.append('- 链接：' + '、'.join(p['links']))
            if p.get('media'):
                lines.append('- 媒体：' + '、'.join(p['media'][:5]))
            lines.append('')
    out_md.write_text('\n'.join(lines))


def main():
    global SINCE, UNTIL, LOOKBACK_DAYS
    args = parse_args()
    LOOKBACK_DAYS = args.days
    input_path = Path(args.input)
    out_dir = Path(args.out_dir) if args.out_dir else input_path.parent
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().astimezone().strftime('%Y%m%d_%H%M%S')
    out_json = out_dir / f'{args.prefix}_{stamp}.json'
    out_md = out_dir / f'{args.prefix}_近{args.days:g}天汇总_{stamp}.md'
    latest_json = out_dir / f'{args.prefix}_raw.json'
    latest_md = out_dir / f'{args.prefix}_近{args.days:g}天汇总.md'

    UNTIL = datetime.now(timezone.utc)
    SINCE = UNTIL - timedelta(days=args.days)
    handles = parse_handles(input_path)
    print(f'handles={len(handles)} since={SINCE.isoformat()} until={UNTIL.isoformat()}')

    existing = []
    if not args.force and latest_json.exists():
        try:
            cached_payload = json.loads(latest_json.read_text())
            if cache_matches_window(cached_payload):
                existing = cached_payload['results']
            else:
                print('cache ignored: window mismatch or legacy cache format', flush=True)
        except Exception as e:
            print(f'cache ignored: {e!r}', flush=True)
            existing = []
    by_handle = {r.get('handle', '').lower(): filter_posts_to_window(r) for r in existing if r.get('status') in {'ok', 'user_not_found_or_unavailable'}}

    results = []
    session = setup_session(args.cookie_file)
    print(f'auth_mode={"authenticated" if getattr(session, "authenticated", False) else "guest"}')
    print(f'graphql_ids UserByScreenName={USER_BY_SCREEN_NAME_ID} UserTweets={USER_TWEETS_ID}')
    for i, h in enumerate(handles, 1):
        if h.lower() in by_handle:
            r = by_handle[h.lower()]
            print(f'[{i}/{len(handles)}] @{h} cached {r["status"]} posts={len(r.get("posts", []))}', flush=True)
        else:
            for attempt in range(3):
                try:
                    r = fetch_recent_for_handle(session, h, args.max_pages)
                    print(f'[{i}/{len(handles)}] @{h} {r["status"]} posts={len(r.get("posts", []))}', flush=True)
                    break
                except Exception as e:
                    print(f'[{i}/{len(handles)}] @{h} error attempt={attempt+1} {e!r}', flush=True)
                    if 'rate_limited' in repr(e).lower() and attempt < 2:
                        time.sleep(args.retry_wait)
                        session = setup_session(args.cookie_file)
                        continue
                    r = {'handle': h, 'status': 'error', 'error': repr(e), 'posts': []}
                    break
            time.sleep(args.sleep)
        results.append(r)
        payload = cache_payload(results)
        for p in (latest_json, out_json):
            p.write_text(json.dumps(payload, ensure_ascii=False, indent=2))
        write_markdown(results, latest_md)
        write_markdown(results, out_md)
    print(f'wrote {latest_md}')
    print(f'wrote {latest_json}')


if __name__ == '__main__':
    main()
