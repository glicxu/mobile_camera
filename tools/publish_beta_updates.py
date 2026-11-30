#!/usr/bin/env python3
"""Refresh public beta metadata from ASC. Run after beta availability changes.

Writes only version, build, expiry and audience; credentials stay on this machine.
Requires PyJWT[crypto] and requests. Review and commit releases/ios-beta.json.
"""
import argparse
import datetime as dt
import json
from pathlib import Path
import time

import jwt
import requests


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--credentials', type=Path,
                        default=Path.home() / '.appstoreconnect/api_keys.json')
    parser.add_argument('--output', type=Path,
                        default=Path(__file__).resolve().parents[1] / 'releases/ios-beta.json')
    args = parser.parse_args()
    config = json.loads(args.credentials.read_text())
    kid = config['default_key_id']
    key = config['keys'][kid]
    token = jwt.encode(
        {'iss': key['issuer_id'], 'iat': int(time.time()),
         'exp': int(time.time()) + 1200, 'aud': 'appstoreconnect-v1'},
        Path(key['private_key_path']).expanduser().read_text(),
        algorithm='ES256', headers={'kid': kid})
    session = requests.Session()
    session.headers['Authorization'] = 'Bearer ' + token
    url = 'https://api.appstoreconnect.apple.com/v1/builds'
    params = {'filter[app]': '6822162016',
              'include': 'preReleaseVersion,buildBetaDetail',
              'sort': '-uploadedDate', 'limit': 200}
    releases = []
    while url:
        response = session.get(url, params=params, timeout=30)
        response.raise_for_status()
        data = response.json()
        included = {(v['type'], v['id']): v['attributes']
                    for v in data.get('included', [])}
        for build in data['data']:
            attrs = build['attributes']
            if attrs['expired'] or attrs['processingState'] != 'VALID':
                continue
            rel = build['relationships']
            version_ref = rel['preReleaseVersion']['data']
            details_ref = rel['buildBetaDetail']['data']
            version = included[(version_ref['type'], version_ref['id'])]
            details = included[(details_ref['type'], details_ref['id'])]
            if version['platform'] != 'IOS':
                continue
            external = details['externalBuildState'] == 'IN_BETA_TESTING'
            internal = details['internalBuildState'] == 'IN_BETA_TESTING'
            if external or internal:
                releases.append({'version': version['version'],
                                 'build': attrs['version'],
                                 'expiresAt': attrs['expirationDate'],
                                 'audience': 'external' if external else 'internal'})
        url = data.get('links', {}).get('next')
        params = None
    # Keep the newest build for each audience. Exclude processing/review-only builds.
    latest = {}
    for release in releases:
        sort_key = lambda r: (tuple(int(n) for n in r['version'].split('.')),
                              tuple(int(n) for n in r['build'].split('.')))
        audience = release['audience']
        if audience not in latest or sort_key(release) > sort_key(latest[audience]):
            latest[audience] = release
    result = {'schemaVersion': 1, 'bundleId': 'com.dalifin.camera',
              'checkedAt': dt.datetime.now(dt.timezone.utc).isoformat(),
              'releases': list(latest.values())}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
