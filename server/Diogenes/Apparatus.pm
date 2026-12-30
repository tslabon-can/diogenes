###########################################################################
# Shows the critical apparatus of one or more printed editions beneath    #
# the text in the browser.                                                #
#                                                                         #
# Each edition of a work is one UTF-8 JSON file in the "apparatus" folder #
# of the library (see library_dir), named by corpus, author, work and     #
# edition: tlg-0086-025-ross.json.  Only the files of the work being read #
# are opened, so that a large library does not slow the pages down.  The  #
# PHI and TLG databases are only read, never changed.                     #
###########################################################################
package Diogenes::Apparatus;
use strict;
use warnings;
use File::Spec;
use File::Basename qw(dirname);
use Encode qw(encode);
use JSON::Tiny qw(decode_json);

# The library is a folder of its own when Diogenes is started with one, so
# that it can be synchronized and moved to another computer.  Otherwise it
# is the settings folder.
sub library_dir
{
    my $library = $ENV{DIOGENES_LIBRARY};
    return $library if defined $library and $library ne '' and -d $library;
    return $Diogenes::Base::config_dir;
}

sub dir { return File::Spec->catdir(library_dir(), 'apparatus') }

# Reads one file; dies with a readable message when that is not possible.
sub read_edition
{
    my $file = shift;
    open my $fh, '<:raw', File::Spec->catfile(dir(), $file) or die "$!\n";
    local $/;
    my $bytes = <$fh>;
    $bytes =~ s/^\xef\xbb\xbf//;  # Windows editors may add a BOM
    return decode_json($bytes);
}

# Citations are compared without regard to case, spaces or leading zeros,
# so that "980A.05" in a file matches "980a.5" in the database.
sub normalize
{
    my $cit = lc(defined $_[0] ? $_[0] : '');
    $cit =~ s/\s+//g;
    $cit =~ s/(^|\.)0+(?=\d)/$1/g;
    return $cit;
}

sub same_number
{
    my ($x, $y) = @_;
    return 0 unless defined $x and defined $y;
    s/^0+(?=\w)// for ($x, $y);
    return lc $x eq lc $y;
}

# Keeps the files of the work last read in memory, because on Windows one
# process answers every request, and turning a page would otherwise read and
# parse them all again.  A file that has changed is read afresh.
my ($cached_work, %cached) = ('');
sub cached
{
    my ($work, $path, $read) = @_;
    ($cached_work, %cached) = ($work) if $work ne $cached_work;
    my $stamp = join '/', (stat $path)[7, 9];
    my $have = $cached{$path};
    return $have->[1] if $have and $have->[0] eq $stamp;
    my $data = $read->();
    $cached{$path} = [$stamp, $data];
    return $data;
}

# Returns every readable edition for this work, and a list of the problems
# met, so that a mistake in one file never prevents the text from showing.
sub editions
{
    my ($corpus, $author, $work) = @_;
    my (@editions, @problems);
    my $dir = dir();
    return (\@editions, \@problems) unless opendir(my $dh, $dir);
    for my $file (sort grep { m/\.json$/i } readdir $dh)
    {
        my $named = $file =~ m/^([a-z]+)-(\w+)-(\w+)-/i;
        if ($named)
        {
            next unless lc $1 eq lc $corpus
                and same_number($2, $author)
                and same_number($3, $work);
        }
        my $data = eval { $named
            ? cached(lc "$corpus-$author-$work", File::Spec->catfile($dir, $file), sub { read_edition($file) })
            : read_edition($file) };
        if ($@ or ref $data ne 'HASH' or ref $data->{entries} ne 'ARRAY')
        {
            my $why = $@ || 'it has no list of entries';
            $why =~ s/ at \S+ line \d+\.?\s*$//;
            warn "Apparatus file $file: $why\n";
            push @problems, "$file could not be read: $why";
            next;
        }
        unless (lc($data->{corpus} || '') eq lc $corpus
            and same_number($data->{author}, $author)
            and same_number($data->{work}, $work))
        {
            push @problems, "$file is named for this work, but its contents say it is for another"
                if $named;
            next;
        }
        $file =~ s/\.json$//i;
        $data->{id} = $file;
        push @editions, $data;
    }
    closedir $dh;
    return (\@editions, \@problems);
}

# Pure ASCII output, so that it is right whatever encoding is in use.
sub html
{
    my $str = defined $_[0] ? $_[0] : '';
    $str =~ s/&/&amp;/g;
    $str =~ s/</&lt;/g;
    $str =~ s/>/&gt;/g;
    $str =~ s/"/&quot;/g;
    $str =~ s/'/&#39;/g;
    $str =~ s/([^\x00-\x7f])/'&#' . ord($1) . ';'/ge;
    return $str;
}

# As above, with A^b or A^{bc} for superscripts, as in manuscript sigla.
sub rich
{
    my $str = html($_[0]);
    $str =~ s/\^\{([^}]*)\}/<sup>$1<\/sup>/g;
    $str =~ s/\^(\w)/<sup>$1<\/sup>/g;
    return $str;
}

# The style and script go into the page itself.  On Windows the server
# answers one request at a time and may wait a second on an idle connection,
# so every separate file can noticeably delay the page.
sub asset
{
    my $file = shift;
    open my $fh, '<', File::Spec->catfile(dirname(__FILE__), '..', $file)
        or die "Could not open $file: $!\n";
    local $/;
    return <$fh>;
}

# An entry is shown when any line it covers is on screen.  $order maps the
# citations on screen to their position.
sub lines_covered
{
    my ($entry, $order) = @_;
    $entry->{from_norm} = normalize($entry->{from}) unless defined $entry->{from_norm};
    my $from = $order->{$entry->{from_norm}};
    my $to = $from;
    if (defined $entry->{to})
    {
        $entry->{to_norm} = normalize($entry->{to}) unless defined $entry->{to_norm};
        $to = $order->{$entry->{to_norm}};
    }
    return unless defined $from or defined $to;
    # One end may be on the previous or the next page.
    $from = 0 unless defined $from;
    $to = (scalar keys %$order) - 1 unless defined $to;
    return if $to < $from;
    return ($from .. $to);
}

# Orders citations such as 1005a.19 and 1005b.2 by their numbers and letters.
sub compare_cits
{
    return compare_parts(cit_parts($_[0]), cit_parts($_[1]));
}

# The two halves of the comparison, for use when one citation is compared
# with many others.
sub cit_parts { return [normalize($_[0]) =~ m/(\d+|[^\d.]+)/g] }

sub compare_parts
{
    my ($x, $y) = @_;
    my $common = @$x < @$y ? @$x : @$y;
    for my $i (0 .. $common - 1)
    {
        my ($p, $q) = ($x->[$i], $y->[$i]);
        my $order = ($p =~ m/^\d/ and $q =~ m/^\d/) ? $p <=> $q : $p cmp $q;
        return $order if $order;
    }
    return @$x <=> @$y;
}

# An edition may list the passages that have been entered so far, so that
# the reader can tell "no variants" from "not entered yet".
sub outside_coverage
{
    my ($coverage, @cits) = @_;
    return 0 unless ref $coverage eq 'ARRAY';
    for my $cit (@cits)
    {
        return 1 unless grep { compare_cits($cit, $_->[0]) >= 0 and
                               compare_cits($cit, $_->[1]) <= 0 } @$coverage;
    }
    return 0;
}

sub print_panel
{
    my ($corpus, $author, $work, $cits) = @_;
    my ($editions, $problems) = editions($corpus, $author, $work);
    return unless @$editions or @$problems;

    my (%order, @shown);
    for my $cit (map { normalize($_) } @{ $cits || [] })
    {
        next if $cit eq '' or exists $order{$cit};
        $order{$cit} = @shown;
        push @shown, $cit;
    }

    print '<style>', asset('apparatus.css'), '</style>',
        '<div id="apparatus"><div id="apparatus-bar"><b>Apparatus</b>';
    for my $ed (@$editions)
    {
        my $id = html($ed->{id});
        print qq{<label title="}, html($ed->{title}), qq{"><input type="checkbox" class="app-toggle" value="$id" checked> },
            html($ed->{short} || $ed->{id}), '</label>';
    }
    print '<a id="apparatus-hide" href="#">Hide</a></div><div id="apparatus-body">';
    print '<div class="app-problem">', html($_), '</div>' for @$problems;

    for my $ed (@$editions)
    {
        my $id = html($ed->{id});
        print qq{<div class="app-edition" data-edition="$id"><div class="app-title">},
            html($ed->{short} || $ed->{id}), '</div>';
        my $found = 0;
        my ($last, $last_page) = ('', '');
        for my $entry (@{ $ed->{entries} })
        {
            next unless ref $entry eq 'HASH';
            my @covered = lines_covered($entry, \%order) or next;
            $found++;
            my $from = normalize($entry->{from});
            my ($page, $line) = $from =~ m/^(.*?)([^.]*)$/;
            if (defined $entry->{to} and normalize($entry->{to}) ne $from)
            {
                my $end = normalize($entry->{to});
                # Leave out the page when it is the same: 26-27
                $end =~ s/^\Q$page\E//;
                $line .= '-' . $end;
            }
            # Name the page or book whenever it changes: 1005b 1
            my $label = $line;
            $label = substr($page, 0, -1) . " $line" if $page ne '' and $page ne $last_page;
            $last_page = $page;
            my $lines = html(join ' ', @shown[@covered]);
            print qq{<span class="app-entry" data-lines="$lines">};
            print '<b title="', html($from), '">', html($label), '</b> ' if $last ne "$from-$line";
            $last = "$from-$line";
            print rich($entry->{text});
            print ' <span class="app-doubt" title="Uncertain transcription: ',
                html($entry->{doubt_note} || 'check the printed page'), '">?</span>'
                if $entry->{doubt};
            # Volumes count from 1, and 1 is taken for granted.
            my $vol = $entry->{pdf_volume} || 1;
            print ' <a class="app-pdf" title="Open the printed page" href="apparatus-pdf/', $id,
                '/', $vol, '.pdf#page=', $1, '">p.</a>'
                if defined pdf_name($ed, $vol) and ($entry->{pdf_page} || '') =~ m/^(\d+)$/;
            print '</span> ';
        }
        if (outside_coverage($ed->{coverage}, @shown))
        {
            print '<div class="app-coverage">Some of these lines have not been entered yet. Entered so far: ',
                html(join '; ', map { "$_->[0] to $_->[1]" } @{ $ed->{coverage} }), '.</div>';
        }
        elsif (not $found)
        {
            print '<i>No entries for these lines.</i>';
        }
        if (ref $ed->{sigla} eq 'HASH' and %{ $ed->{sigla} })
        {
            print '<details><summary>Sigla</summary>';
            print '<div><b>', rich($_), '</b> ', rich($ed->{sigla}{$_}), '</div>'
                for sort keys %{ $ed->{sigla} };
            print '</details>';
        }
        print '</div>';
    }
    print '</div></div><a id="apparatus-show" href="#">Show apparatus</a>',
        '<script>', asset('apparatus.js'), '</script>';
}

# The file name of the PDF of one volume.  An edition has either one "pdf"
# or, when it is in several volumes, a list of them.
sub pdf_name
{
    my ($ed, $vol) = @_;
    return undef unless $vol =~ m/^[1-9]\d*$/;
    my @names = ref $ed->{pdf} eq 'ARRAY' ? @{ $ed->{pdf} } : ($ed->{pdf});
    my $name = $names[$vol - 1];
    return undef unless defined $name and $name =~ m/\.pdf$/i;
    return $name;
}

# The path of the PDF of an edition, or undef.  The id comes from a URL, so
# it is only ever compared with the names of files that exist.  PDFs are in
# the "pdf" folder of the library or beside the apparatus files.
sub pdf_path
{
    my ($id, $vol) = @_;
    opendir(my $dh, dir()) or return undef;
    my ($file) = grep { m/^(.*)\.json$/i and $1 eq $id } readdir $dh;
    closedir $dh;
    return undef unless defined $file;
    my $data = eval { read_edition($file) };
    return undef unless ref $data eq 'HASH';
    my $name = pdf_name($data, $vol || 1);
    return undef unless defined $name;
    # Perl's file functions on Windows take names in the local code page.
    $name = encode($Diogenes::Base::code_page || 'UTF-8', $name);
    return $name if File::Spec->file_name_is_absolute($name);
    my $path = File::Spec->catfile(library_dir(), 'pdf', $name);
    return -e $path ? $path : File::Spec->catfile(dir(), $name);
}

1;
