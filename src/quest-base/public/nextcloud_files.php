<?php
// The files in your Nextcloud: looking, making a folder, moving and deleting. files.php sends them back and forth.
declare(strict_types=1);

/** What is in a folder. The folder itself comes first in Nextcloud's answer, and is left out. */
function nc_folder(array $a, string $path): array
{
    $ask =
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns"><d:prop><d:resourcetype/><d:getlastmodified/><oc:size/><nc:has-preview/></d:prop></d:propfind>';
    [$status, , $h] = nc_dav($a, 'PROPFIND', $path, ['Depth: 1', 'Content-Type: application/xml'], $ask);
    $xml = web_text($h);
    nc_ok($status, 'open that folder');
    $list = [];
    foreach (array_slice(explode('<d:response>', $xml), 2) as $r) {
        $get = fn(string $tag) => preg_match("~<$tag>([^<]*)</$tag>~", $r, $m)
            ? html_entity_decode($m[1], ENT_QUOTES | ENT_XML1, 'UTF-8')
            : '';
        $list[] = [
            'name' => rawurldecode(basename(rtrim($get('d:href'), '/'))),
            'folder' => str_contains($r, '<d:collection/>'),
            'size' => (int) $get('oc:size'),
            'at' => (int) strtotime($get('d:getlastmodified')),
            'thumb' => $get('nc:has-preview') === 'true',
        ];
    }
    return $list;
}

function nc_list(array $in): array
{
    return nc_folder(nc_need(), nc_path(text_in($in, 'path')));
}

function nc_mkdir(array $in): array
{
    [$status, , $h] = nc_dav(nc_need(), 'MKCOL', nc_path(text_in($in, 'path')) ?: abort(422, 'Give it a name'));
    fclose($h);
    nc_ok($status, 'make a folder here');
    return OK;
}

/** Also renames. */
function nc_move(array $in): array
{
    $a = nc_need();
    [$from, $to] = [nc_path(text_in($in, 'path')), nc_path(text_in($in, 'to'))];
    abort_unless($from !== '' && $to !== '', 422, 'Give it a name');
    [$status, , $h] = nc_dav($a, 'MOVE', $from, [nc_dest($a, $to), 'Overwrite: F']);
    fclose($h);
    nc_ok($status, 'move that');
    return OK;
}

/** Goes to the bin in Nextcloud. */
function nc_delete(array $in): array
{
    [$status, , $h] = nc_dav(
        nc_need(),
        'DELETE',
        nc_path(text_in($in, 'path')) ?: abort(422, 'Choose something to delete'),
    );
    fclose($h);
    nc_ok($status, 'delete that');
    return OK;
}
