###########################################################################
# Shows the critical apparatus of one or more printed editions beneath    #
# the text in the browser.                                                #
#                                                                         #
# Each edition of a work is one UTF-8 JSON file in the "apparatus" folder #
# of the user's Diogenes settings folder.  The PHI and TLG databases are  #
# only read, never changed.                                               #
###########################################################################
package Diogenes::Apparatus;
use strict;
use warnings;
use File::Spec;
use File::Basename qw(dirname);
use JSON::Tiny qw(decode_json);

sub dir { return File::Spec->catdir($Diogenes::Base::config_dir, 'apparatus') }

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
        my $data = eval {
            open my $fh, '<:raw', File::Spec->catfile($dir, $file) or die "$!\n";
            local $/;
            my $bytes = <$fh>;
            $bytes =~ s/^\xef\xbb\xbf//;  # Windows editors may add a BOM
            decode_json($bytes);
        };
        if ($@ or ref $data ne 'HASH' or ref $data->{entries} ne 'ARRAY')
        {
            my $why = $@ || 'it has no list of entries';
            $why =~ s/ at \S+ line \d+\.?\s*$//;
            warn "Apparatus file $file: $why\n";
            push @problems, "$file could not be read: $why";
            next;
        }
        next unless lc($data->{corpus} || '') eq lc $corpus
            and same_number($data->{author}, $author)
            and same_number($data->{work}, $work);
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
    my $from = $order->{normalize($entry->{from})};
    my $to = defined $entry->{to} ? $order->{normalize($entry->{to})} : $from;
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
    my @x = normalize($_[0]) =~ m/(\d+|[^\d.]+)/g;
    my @y = normalize($_[1]) =~ m/(\d+|[^\d.]+)/g;
    while (@x and @y)
    {
        my ($x, $y) = (shift @x, shift @y);
        my $order = ($x =~ m/^\d/ and $y =~ m/^\d/) ? $x <=> $y : $x cmp $y;
        return $order if $order;
    }
    return @x <=> @y;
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
            print ' <a class="app-pdf" title="Open the printed page" href="apparatus-pdf/', $id,
                '.pdf#page=', $1, '">p.</a>'
                if $ed->{pdf} and ($entry->{pdf_page} || '') =~ m/^(\d+)$/;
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

# The path of the PDF of an edition, or undef.  The id comes from a URL, so
# it is only ever compared with the names of files that exist.  A relative
# path is taken from the apparatus folder.
sub pdf_path
{
    my $id = shift;
    my $dir = dir();
    opendir(my $dh, $dir) or return undef;
    my ($file) = grep { $_ eq "$id.json" } readdir $dh;
    closedir $dh;
    return undef unless defined $file;
    my $data = eval {
        open my $fh, '<:raw', File::Spec->catfile($dir, $file) or die "$!\n";
        local $/;
        my $bytes = <$fh>;
        $bytes =~ s/^\xef\xbb\xbf//;
        decode_json($bytes);
    };
    return undef unless ref $data eq 'HASH' and ($data->{pdf} || '') =~ m/\.pdf$/i;
    my $path = $data->{pdf};
    $path = File::Spec->catfile($dir, $path) unless File::Spec->file_name_is_absolute($path);
    return $path;
}

1;
